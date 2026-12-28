package com.omnireader.feature.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.OmniSurfacePalette
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle

private val NAV_RAIL_WIDTH = 76.dp
private const val LIGHT_GLASS_BASE_HEX = "#F6F5F1"
private const val DARK_GLASS_BASE_HEX = "#1B1C20"

/**
 * Adaptive 3-tab navigation shell (`书架`, `探索`, `设置`):
 * - Compact (`SM`): bottom frosted-glass bar (`enableBackdropBlur = false`, top specular hairline)
 * - Medium / Expanded (`MD` / `LG`): left warm-paper Navigation Rail (`76.dp`) with capsule active indicator
 */
@Composable
internal fun WeReadMainShell(
    selectedDestination: TopLevelDestination,
    onSelectDestination: (TopLevelDestination) -> Unit,
    visibleDestinations: List<TopLevelDestination> = TopLevelDestination.entries,
    content: @Composable (Modifier) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    val reduceMotion = LocalOmniReduceMotion.current
    val bookAnimScope = LocalBookAnimatedVisibilityScope.current
    val chromeShiftPx = with(LocalDensity.current) { OmniMotion.NAV_CHROME_EXIT_SHIFT_DP.dp.roundToPx() }
    val chromeMotionMs = OmniMotion.resolveMotionDurationMs(
        baseMs = OmniMotion.BOOK_MORPH_FADE_MS,
        reduceMotion = reduceMotion,
    )

    val railMotionModifier: Modifier = if (bookAnimScope != null && chromeMotionMs > 0) {
        with(bookAnimScope) {
            Modifier.animateEnterExit(
                enter = slideInHorizontally(
                    animationSpec = tween(chromeMotionMs, easing = FastOutSlowInEasing),
                    initialOffsetX = { -chromeShiftPx },
                ) + fadeIn(animationSpec = tween(chromeMotionMs, easing = FastOutSlowInEasing)),
                exit = slideOutHorizontally(
                    animationSpec = tween((chromeMotionMs * 0.8f).toInt(), easing = FastOutSlowInEasing),
                    targetOffsetX = { -chromeShiftPx },
                ) + fadeOut(animationSpec = tween((chromeMotionMs * 0.8f).toInt(), easing = FastOutSlowInEasing)),
            )
        }
    } else {
        Modifier
    }

    val bottomBarMotionModifier: Modifier = if (bookAnimScope != null && chromeMotionMs > 0) {
        with(bookAnimScope) {
            Modifier.animateEnterExit(
                enter = slideInVertically(
                    animationSpec = tween(chromeMotionMs, easing = FastOutSlowInEasing),
                    initialOffsetY = { chromeShiftPx },
                ) + fadeIn(animationSpec = tween(chromeMotionMs, easing = FastOutSlowInEasing)),
                exit = slideOutVertically(
                    animationSpec = tween((chromeMotionMs * 0.8f).toInt(), easing = FastOutSlowInEasing),
                    targetOffsetY = { chromeShiftPx },
                ) + fadeOut(animationSpec = tween((chromeMotionMs * 0.8f).toInt(), easing = FastOutSlowInEasing)),
            )
        }
    } else {
        Modifier
    }

    val screenWidthDp = LocalConfiguration.current.screenWidthDp.toFloat()
    val layoutSpec = remember(screenWidthDp) { resolveOmniLayoutSpec(screenWidthDp) }
    val useRail = layoutSpec.breakpoint != OmniBreakpoint.SM

    // Avoid BoxWithConstraints (SubcomposeLayout) inside SharedTransitionLayout so Compose
    // LookaheadScope propagates sharedBounds target coordinates cleanly to Bookshelf cards.
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(surfacePalette.paperCanvas),
    ) {

        if (useRail) {
            Row(modifier = Modifier.fillMaxSize()) {
                Box(modifier = railMotionModifier.fillMaxHeight()) {
                    ExpandedNavigationRail(
                        selectedDestination = selectedDestination,
                        visibleDestinations = visibleDestinations,
                        surfacePalette = surfacePalette,
                        onSelectDestination = onSelectDestination,
                    )
                }
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .statusBarsPadding(),
                ) {
                    content(Modifier.fillMaxSize())
                }
            }
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .statusBarsPadding(),
                ) {
                    content(Modifier.fillMaxSize())
                }
                Box(modifier = bottomBarMotionModifier.fillMaxWidth()) {
                    CompactGlassBottomBar(
                        selectedDestination = selectedDestination,
                        visibleDestinations = visibleDestinations,
                        surfacePalette = surfacePalette,
                        onSelectDestination = onSelectDestination,
                    )
                }
            }
        }
    }
}

@Composable
private fun CompactGlassBottomBar(
    selectedDestination: TopLevelDestination,
    visibleDestinations: List<TopLevelDestination>,
    surfacePalette: OmniSurfacePalette,
    onSelectDestination: (TopLevelDestination) -> Unit,
) {
    val glassStyle = remember(surfacePalette.isDark) {
        resolveReaderGlassStyle(
            bgHex = if (surfacePalette.isDark) DARK_GLASS_BASE_HEX else LIGHT_GLASS_BASE_HEX,
            isDark = surfacePalette.isDark,
        )
    }
    val pillBg = surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.20f else 0.12f)

    OmniGlassSurface(
        glassStyle = glassStyle,
        shape = RectangleShape,
        enableBackdropBlur = false,
        shadowElevation = 4.dp,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            HorizontalDivider(
                thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                color = surfacePalette.inkHairline,
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding(),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .widthIn(max = 520.dp)
                        .height(58.dp),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    visibleDestinations.forEach { dest ->
                        val selected = selectedDestination == dest
                        val tint = if (selected) surfacePalette.accent else surfacePalette.inkSecondary
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .omniPressable { onSelectDestination(dest) }
                                .semantics { contentDescription = dest.label },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(if (selected) pillBg else surfacePalette.paperSurface.copy(alpha = 0f))
                                    .padding(horizontal = 16.dp, vertical = 4.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                WeReadLineIcon(
                                    name = destinationIcon(dest),
                                    tint = tint,
                                    size = 20.dp,
                                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                                )
                            }
                            Spacer(modifier = Modifier.height(2.dp))
                            Text(
                                text = dest.label,
                                color = tint,
                                fontSize = 11.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ExpandedNavigationRail(
    selectedDestination: TopLevelDestination,
    visibleDestinations: List<TopLevelDestination>,
    surfacePalette: OmniSurfacePalette,
    onSelectDestination: (TopLevelDestination) -> Unit,
) {
    val pillBg = surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.20f else 0.12f)

    Row(
        modifier = Modifier
            .width(NAV_RAIL_WIDTH)
            .fillMaxHeight()
            .background(surfacePalette.paperSurface),
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .statusBarsPadding()
                .navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_150, Alignment.CenterVertically),
        ) {
            visibleDestinations.forEach { dest ->
                val selected = selectedDestination == dest
                val tint = if (selected) surfacePalette.accent else surfacePalette.inkSecondary
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = OmniSpacingTokens.SPACE_050)
                        .omniPressable { onSelectDestination(dest) }
                        .padding(vertical = OmniSpacingTokens.SPACE_050)
                        .semantics { contentDescription = dest.label },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .size(width = 50.dp, height = 32.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(if (selected) pillBg else surfacePalette.paperSurface.copy(alpha = 0f)),
                        contentAlignment = Alignment.Center,
                    ) {
                        WeReadLineIcon(
                            name = destinationIcon(dest),
                            tint = tint,
                            size = 20.dp,
                            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                        )
                    }
                    Text(
                        text = dest.label,
                        color = tint,
                        fontSize = 11.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                    )
                }
            }
        }
        Box(
            modifier = Modifier
                .width(OmniShapeTokens.HAIRLINE_WIDTH)
                .fillMaxHeight()
                .background(surfacePalette.inkHairline),
        )
    }
}

internal tailrec fun findHostActivity(ctx: Context): Activity? = when (ctx) {
    is Activity -> ctx
    is ContextWrapper -> findHostActivity(ctx.baseContext)
    else -> null
}

private fun destinationIcon(destination: TopLevelDestination): WeReadIconName = when (destination) {
    TopLevelDestination.BOOKSHELF -> WeReadIconName.BOOKSHELF
    TopLevelDestination.STATS -> WeReadIconName.STATS
    TopLevelDestination.EXPLORE -> WeReadIconName.EXPLORE
    TopLevelDestination.SETTINGS -> WeReadIconName.SETTINGS
}

internal const val SAMPLE_TXT_CONTENT = """第一章 陨落的天才
萧炎看着测验魔石碑上面闪亮得甚至有些刺眼的五个大字，嘴角有着一抹自嘲。
三年之前，他曾是乌坦城最为耀眼的少年，如今却沦为众人茶余饭后的谈资。
微风拂过青石广场，他轻轻攥紧了拳头，转身走向人群之外。

第二章 斗气大陆
这片大陆属于斗气的世界，没有花俏艳丽的魔法，有的，仅仅是繁衍到巅峰的斗气。
夜幕降临，后山静谧无声，一枚古朴的黑色戒指在月光下泛起微弱的涟漪。
"""

fun defaultSampleBooks(): List<Book> = listOf(
    Book(
        bookId = "local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845",
        format = BookFormat.TXT,
        title = "斗破苍穹（示例）",
        author = "天蚕土豆",
        sourceType = BookOriginType.LOCAL,
        fileSize = 131L,
        partialHash = "1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845",
        charset = "UTF-8",
        totalChapters = 2,
        addedAt = 1730000000000L,
        lastReadAt = 1730000100000L,
        progressRatio = 0.0,
        currentLocator = Locator(
            format = BookFormat.TXT,
            progressRatio = 0.0,
            chapterIndex = 0,
            chapterTitle = "第一章 陨落的天才",
            charOffset = 0,
            anchorText = "第一章 陨落的天才",
        ),
    ),
    Book(
        bookId = "local:7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198",
        format = BookFormat.EPUB,
        title = "三体",
        author = "刘慈欣",
        sourceType = BookOriginType.LOCAL,
        fileSize = 65536L,
        partialHash = "7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198",
        totalChapters = 36,
        addedAt = 1730000000000L,
        lastReadAt = 1730000200000L,
        progressRatio = 0.45,
        currentLocator = Locator(
            format = BookFormat.EPUB,
            progressRatio = 0.45,
            chapterIndex = 8,
            chapterTitle = "红岸基地",
            epubCfi = "epubcfi(/6/18[chap08]!/4/2/14/1:22)",
        ),
    ),
    Book(
        bookId = "local:01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950",
        format = BookFormat.PDF,
        title = "深入理解计算机系统",
        author = "Randal E. Bryant",
        sourceType = BookOriginType.LOCAL,
        fileSize = 131072L,
        partialHash = "01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950",
        totalChapters = 12,
        addedAt = 1730000000000L,
        lastReadAt = 1730000300000L,
        progressRatio = 0.36,
        currentLocator = Locator(
            format = BookFormat.PDF,
            progressRatio = 0.36,
            pageIndex = 144,
            scrollYRatio = 0.5,
        ),
    ),
)
