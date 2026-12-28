package com.omnireader.feature.ui.theme

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Monochrome 24x24 line icon set matching HarmonyOS WeReadIcons.ets 1:1.
 */
enum class WeReadIconName {
    BOOKSHELF,
    SOURCES,
    SYNC,
    SEARCH,
    PLUS,
    MORE,
    MORE_HORIZ,
    BACK,
    TOC,
    PROGRESS,
    THEME,
    TYPOGRAPHY,
    MOON,
    SUN,
    SUN_DIM,
    BOOKMARK,
    PLAY,
    PAUSE,
    SKIP_NEXT,
    CLOSE,
    CHEVRON_UP,
    CHEVRON_DOWN,
    VIEW_GRID,
    VIEW_LIST,
    FOLDER,
    CHECK_BOX,
    BACKUP,
    SWITCH_SOURCE,
    DOWNLOAD,
    REFRESH,
    TIMER,
    LOOKUP,
    EXPORT_MD,
    WIFI_TRANSFER,
    OPDS_CATALOG,
    COPY,
    FILTER_PURIFY,
    HEALTH_CHECK,
    EXPLORE,
    SETTINGS,
    CHEVRON_RIGHT,
    HEADPHONES,
    HIGHLIGHT_NOTE,
    PIN,
    EDIT,
    DELETE,
    SORT,
    HISTORY,
    CHARSET,
    CHECK,
    CHEVRON_LEFT,
    MINUS,
    BOOK_OPEN,
    INFO,
    SLIDERS,
    INDENT,
    HEART,
    STATS,
}

fun weReadIconPathData(name: WeReadIconName): String = when (name) {
    WeReadIconName.BOOKSHELF ->
        "M2.5 5.8C2.5 4.8 3.3 4 4.3 4H9C10.7 4 12 5.3 12 7V19.5C12 18.4 10.7 17.5 9 17.5H4.3C3.3 17.5 2.5 16.7 2.5 15.7V5.8ZM21.5 5.8C21.5 4.8 20.7 4 19.7 4H15C13.3 4 12 5.3 12 7V19.5C12 18.4 13.3 17.5 15 17.5H19.7C20.7 17.5 21.5 16.7 21.5 15.7V5.8Z"
    WeReadIconName.SOURCES ->
        "M12 20.5C16.69 20.5 20.5 16.69 20.5 12C20.5 7.31 16.69 3.5 12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5ZM3.9 9.2H20.1M3.9 14.8H20.1M12 3.5C14.1 5.9 15.3 8.9 15.3 12C15.3 15.1 14.1 18.1 12 20.5M12 3.5C9.9 5.9 8.7 8.9 8.7 12C8.7 15.1 9.9 18.1 12 20.5"
    WeReadIconName.SYNC ->
        "M7.2 18.5H17.3C19.6 18.5 21.4 16.7 21.4 14.5C21.4 12.5 19.9 10.8 18.0 10.5C17.4 7.5 14.7 5.5 11.7 5.5C8.5 5.5 5.8 7.9 5.5 11.1C3.8 11.5 2.6 13.0 2.6 14.9C2.6 16.9 4.5 18.5 7.2 18.5Z"
    WeReadIconName.SEARCH ->
        "M10.8 17.6C14.56 17.6 17.6 14.56 17.6 10.8C17.6 7.04 14.56 4 10.8 4C7.04 4 4 7.04 4 10.8C4 14.56 7.04 17.6 10.8 17.6ZM15.9 15.9L20.2 20.2"
    WeReadIconName.PLUS ->
        "M12 4.8V19.2M4.8 12H19.2"
    WeReadIconName.MORE ->
        "M12 5.2A0.9 0.9 0 1 0 12 7A0.9 0.9 0 1 0 12 5.2ZM12 11.1A0.9 0.9 0 1 0 12 12.9A0.9 0.9 0 1 0 12 11.1ZM12 17A0.9 0.9 0 1 0 12 18.8A0.9 0.9 0 1 0 12 17Z"
    WeReadIconName.MORE_HORIZ ->
        "M6 11.1A0.9 0.9 0 1 0 6 12.9A0.9 0.9 0 1 0 6 11.1ZM12 11.1A0.9 0.9 0 1 0 12 12.9A0.9 0.9 0 1 0 12 11.1ZM18 11.1A0.9 0.9 0 1 0 18 12.9A0.9 0.9 0 1 0 18 11.1Z"
    WeReadIconName.BACK ->
        "M15 5L8 12L15 19"
    WeReadIconName.TOC ->
        "M8.5 6.5H20M8.5 12H20M8.5 17.5H20M4.2 6.5H4.9M4.2 12H4.9M4.2 17.5H4.9"
    WeReadIconName.PROGRESS ->
        "M12 20.5C16.69 20.5 20.5 16.69 20.5 12C20.5 7.31 16.69 3.5 12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5ZM12 7.2V12L15.4 14"
    WeReadIconName.THEME ->
        "M12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5C13.2 20.5 14 19.7 14 18.6C14 18.1 13.8 17.7 13.5 17.4C13.2 17.1 13.0 16.7 13.0 16.2C13.0 15.2 13.8 14.5 14.8 14.5H16.9C18.9 14.5 20.5 12.9 20.5 10.9C20.5 6.8 16.7 3.5 12 3.5ZM7.6 10.8H8.2M10.2 7.6H10.8M14.2 7.8H14.8"
    WeReadIconName.TYPOGRAPHY ->
        "M3.8 18L7.8 6.2L11.8 18M5.1 14.4H10.5M19.8 18V12.6C19.8 10.9 18.6 9.8 16.9 9.8C15.5 9.8 14.6 10.4 14.2 11.2M19.8 13.8H16.6C15.0 13.8 14.0 14.7 14.0 15.9C14.0 17.1 15.0 18 16.5 18C17.9 18 19.0 17.3 19.8 16.2"
    WeReadIconName.MOON ->
        "M19.2 14.3C17.9 14.9 16.4 15.1 14.9 14.8C11.4 14.1 9.1 10.7 9.8 7.2C10.1 5.9 10.8 4.8 11.7 3.9C7.6 4.1 4.2 7.3 3.9 11.5C3.6 16.2 7.1 20.2 11.8 20.5C15.2 20.7 18.2 18.7 19.6 15.7C19.7 15.2 19.5 14.6 19.2 14.3Z"
    WeReadIconName.SUN ->
        "M12 15.8C14.1 15.8 15.8 14.1 15.8 12C15.8 9.9 14.1 8.2 12 8.2C9.9 8.2 8.2 9.9 8.2 12C8.2 14.1 9.9 15.8 12 15.8ZM12 2.8V4.8M12 19.2V21.2M2.8 12H4.8M19.2 12H21.2M5.5 5.5L6.9 6.9M17.1 17.1L18.5 18.5M18.5 5.5L17.1 6.9M6.9 17.1L5.5 18.5"
    WeReadIconName.SUN_DIM ->
        "M12 15.0C13.66 15.0 15.0 13.66 15.0 12C15.0 10.34 13.66 9.0 12 9.0C10.34 9.0 9.0 10.34 9.0 12C9.0 13.66 10.34 15.0 12 15.0ZM12 4.5V5.3M12 18.7V19.5M4.5 12H5.3M18.7 12H19.5M6.7 6.7L7.3 7.3M16.7 16.7L17.3 17.3M17.3 6.7L16.7 7.3M7.3 16.7L6.7 17.3"
    WeReadIconName.BOOKMARK ->
        "M6.5 4.5H17.5V20L12 16.2L6.5 20V4.5Z"
    WeReadIconName.PLAY ->
        "M7.5 5.5L18.5 12L7.5 18.5V5.5Z"
    WeReadIconName.PAUSE ->
        "M8.5 5.5V18.5M15.5 5.5V18.5"
    WeReadIconName.SKIP_NEXT ->
        "M5.5 6L14.5 12L5.5 18V6ZM17.5 6V18"
    WeReadIconName.CLOSE ->
        "M6 6L18 18M18 6L6 18"
    WeReadIconName.CHEVRON_UP ->
        "M6 15L12 9L18 15"
    WeReadIconName.CHEVRON_DOWN ->
        "M6 9L12 15L18 9"
    WeReadIconName.CHEVRON_RIGHT ->
        "M9 6L15 12L9 18"
    WeReadIconName.EXPLORE ->
        "M12 20.5C16.69 20.5 20.5 16.69 20.5 12C20.5 7.31 16.69 3.5 12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5ZM15.5 8.5L13.6 13.6L8.5 15.5L10.4 10.4L15.5 8.5Z"
    WeReadIconName.SETTINGS ->
        "M12 15.2C13.77 15.2 15.2 13.77 15.2 12C15.2 10.23 13.77 8.8 12 8.8C10.23 8.8 8.8 10.23 8.8 12C8.8 13.77 10.23 15.2 12 15.2ZM12 3.5V5.6M12 18.4V20.5M3.5 12H5.6M18.4 12H20.5M5.9 5.9L7.4 7.4M16.6 16.6L18.1 18.1M18.1 5.9L16.6 7.4M7.4 16.6L5.9 18.1"
    WeReadIconName.VIEW_GRID ->
        "M4 4H10V10H4V4ZM14 4H20V10H14V4ZM4 14H10V20H4V14ZM14 14H20V20H14V14Z"
    WeReadIconName.VIEW_LIST ->
        "M4 6H6.5M9.5 6H20M4 12H6.5M9.5 12H20M4 18H6.5M9.5 18H20"
    WeReadIconName.FOLDER ->
        "M3.5 6.5C3.5 5.4 4.4 4.5 5.5 4.5H9.5L11.5 6.8H18.5C19.6 6.8 20.5 7.7 20.5 8.8V17.5C20.5 18.6 19.6 19.5 18.5 19.5H5.5C4.4 19.5 3.5 18.6 3.5 17.5V6.5Z"
    WeReadIconName.CHECK_BOX ->
        "M5 4.5H19C19.8 4.5 20.5 5.2 20.5 6V18C20.5 18.8 19.8 19.5 19 19.5H5C4.2 19.5 3.5 18.8 3.5 18V6C3.5 5.2 4.2 4.5 5 4.5ZM8 12.2L10.8 15L16.2 9.2"
    WeReadIconName.BACKUP ->
        "M12 15.5V4.5M8.2 8.2L12 4.5L15.8 8.2M4.5 14.5V18C4.5 18.8 5.2 19.5 6 19.5H18C18.8 19.5 19.5 18.8 19.5 18V14.5"
    WeReadIconName.SWITCH_SOURCE ->
        "M4.5 8.5H19.5M15.5 4.5L19.5 8.5L15.5 12.5M19.5 15.5H4.5M8.5 11.5L4.5 15.5L8.5 19.5"
    WeReadIconName.DOWNLOAD ->
        "M12 4.5V15.5M8.2 11.8L12 15.5L15.8 11.8M4.5 18.5H19.5"
    WeReadIconName.REFRESH ->
        "M19.5 12A7.5 7.5 0 1 1 17.3 6.7M19.5 4.5V8.5H15.5"
    WeReadIconName.TIMER ->
        "M12 20.5A7.5 7.5 0 1 0 12 5.5A7.5 7.5 0 1 0 12 20.5ZM12 9V13L14.5 14.5M9.5 3H14.5"
    WeReadIconName.LOOKUP ->
        "M10.5 16.5A6 6 0 1 0 10.5 4.5A6 6 0 1 0 10.5 16.5ZM15 15L19.5 19.5M8 10.5H13M10.5 8V13"
    WeReadIconName.EXPORT_MD ->
        "M12 4.5V15.5M8.5 8L12 4.5L15.5 8M5 14.5V18.5C5 19.1 5.4 19.5 6 19.5H18C18.6 19.5 19 19.1 19 18.5V14.5"
    WeReadIconName.WIFI_TRANSFER ->
        "M3.5 9.5C8.3 5.2 15.7 5.2 20.5 9.5M6.8 13C9.7 10.4 14.3 10.4 17.2 13M10 16.5C11.1 15.5 12.9 15.5 14 16.5M12 19.2H12.1"
    WeReadIconName.OPDS_CATALOG ->
        "M4.5 5.5H19.5V10.5H4.5V5.5ZM4.5 13.5H19.5V18.5H4.5V13.5ZM7.5 8H7.6M7.5 16H7.6M11 8H16.5M11 16H16.5"
    WeReadIconName.COPY ->
        "M9 9H19V19H9V9ZM5 15H4.5C3.9 15 3.5 14.6 3.5 14V5C3.5 4.4 3.9 4 4.5 4H13.5C14.1 4 14.5 4.4 14.5 5V5.5"
    WeReadIconName.FILTER_PURIFY ->
        "M4 5.5H20L14 12.2V18.5L10 16.5V12.2L4 5.5Z"
    WeReadIconName.HEALTH_CHECK ->
        "M12 20.5C16.69 20.5 20.5 16.69 20.5 12C20.5 7.31 16.69 3.5 12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5ZM7 12H9.5L11 9L13 15L14.5 12H17"
    WeReadIconName.HEADPHONES ->
        "M4.5 14V12C4.5 7.86 7.86 4.5 12 4.5C16.14 4.5 19.5 7.86 19.5 12V14M4.5 14C4.5 12.9 5.4 12 6.5 12H7.5C8.1 12 8.5 12.4 8.5 13V18C8.5 18.6 8.1 19 7.5 19H6.5C5.4 19 4.5 18.1 4.5 17V14ZM19.5 14C19.5 12.9 18.6 12 17.5 12H16.5C15.9 12 15.5 12.4 15.5 13V18C15.5 18.6 15.9 19 16.5 19H17.5C18.6 19 19.5 18.1 19.5 17V14Z"
    WeReadIconName.HIGHLIGHT_NOTE ->
        "M5 4.5H16.5L19.5 7.5V19.5H5V4.5ZM8.5 10H15.5M8.5 13.5H15.5M8.5 17H12.5"
    WeReadIconName.PIN ->
        "M14.5 4.5L19.5 9.5L16 13L15.5 16.5L7.5 8.5L11 8L14.5 4.5ZM11.5 12.5L5 19"
    WeReadIconName.EDIT ->
        "M15.8 4.6L19.4 8.2L8.8 18.8H5.2V15.2L15.8 4.6ZM13.6 6.8L17.2 10.4"
    WeReadIconName.DELETE ->
        "M4.5 7H19.5M9.5 4.5H14.5M6.5 7L7.3 18.6C7.4 19.4 8 20 8.8 20H15.2C16 20 16.6 19.4 16.7 18.6L17.5 7M10 10.5V16.5M14 10.5V16.5"
    WeReadIconName.SORT ->
        "M4.5 7H19.5M7 12H17M10 17H14"
    WeReadIconName.HISTORY ->
        "M4.5 12A7.5 7.5 0 1 0 6.7 6.7M4.5 4.5V8.5H8.5M12 8.2V12.2L14.8 14"
    WeReadIconName.CHARSET ->
        "M4.5 6.5H19.5V17.5H4.5V6.5ZM8 10.5L10 12L8 13.5M12.2 13.5H16"
    WeReadIconName.CHECK ->
        "M5.2 12.5L9.8 17.1L18.8 7.5"
    WeReadIconName.CHEVRON_LEFT ->
        "M15 6L9 12L15 18"
    WeReadIconName.MINUS ->
        "M5.2 12H18.8"
    WeReadIconName.BOOK_OPEN ->
        "M3.5 6.5C3.5 5.7 4.2 5 5 5H9.5C10.9 5 12 6.1 12 7.5V19C12 17.9 10.9 17 9.5 17H5C4.2 17 3.5 16.3 3.5 15.5V6.5ZM20.5 6.5C20.5 5.7 19.8 5 19 5H14.5C13.1 5 12 6.1 12 7.5V19C12 17.9 13.1 17 14.5 17H19C19.8 17 20.5 16.3 20.5 15.5V6.5Z"
    WeReadIconName.INFO ->
        "M12 20.5C16.69 20.5 20.5 16.69 20.5 12C20.5 7.31 16.69 3.5 12 3.5C7.31 3.5 3.5 7.31 3.5 12C3.5 16.69 7.31 20.5 12 20.5ZM12 11V16.2M12 7.8H12.1"
    WeReadIconName.SLIDERS ->
        "M4.5 7.5H19.5M4.5 16.5H19.5M8.5 5V10M15.5 14V19"
    WeReadIconName.INDENT ->
        "M4.5 6.5H19.5M10.5 11.5H19.5M10.5 16.5H19.5M4.5 10.5L7.5 13.5L4.5 16.5"
    WeReadIconName.HEART ->
        "M12 20.2C12 20.2 4 14.8 4 9.2C4 6.5 6.1 4.5 8.6 4.5C10.1 4.5 11.3 5.2 12 6.3C12.7 5.2 13.9 4.5 15.4 4.5C17.9 4.5 20 6.5 20 9.2C20 14.8 12 20.2 12 20.2Z"
    WeReadIconName.STATS ->
        "M5.5 19.5V12.5M12 19.5V5.5M18.5 19.5V9.5M3.5 19.5H20.5"
}

@Composable
fun WeReadLineIcon(
    name: WeReadIconName,
    tint: Color,
    modifier: Modifier = Modifier,
    size: Dp = 20.dp,
    strokeWidth: Dp = WeReadDesignTokens.ICON_STROKE_WIDTH,
    filled: Boolean = false,
    contentDescription: String? = null,
) {
    val basePath = remember(name) {
        PathParser().parsePathString(weReadIconPathData(name)).toPath()
    }
    val semanticsModifier = if (contentDescription != null) {
        modifier.semantics { this.contentDescription = contentDescription }
    } else {
        modifier
    }
    Canvas(modifier = semanticsModifier.size(size)) {
        val scale = this.size.minDimension / 24f
        val scaledPath = Path().apply {
            addPath(basePath)
            transform(Matrix().apply { scale(scale, scale) })
        }
        if (filled) {
            drawPath(
                path = scaledPath,
                color = tint,
                style = Fill,
            )
        }
        drawPath(
            path = scaledPath,
            color = tint,
            style = Stroke(
                width = strokeWidth.toPx(),
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            ),
        )
    }
}
