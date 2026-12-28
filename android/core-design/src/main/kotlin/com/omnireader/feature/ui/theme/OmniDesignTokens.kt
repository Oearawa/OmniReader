package com.omnireader.feature.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.util.Locale
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * Frozen 1:1 cross-platform spacing ladder and semantic spacing tokens.
 */
object OmniSpacingTokens {
    const val SPACE_025_DP: Int = 2
    const val SPACE_050_DP: Int = 4
    const val SPACE_100_DP: Int = 8
    const val SPACE_150_DP: Int = 12
    const val SPACE_200_DP: Int = 16
    const val SPACE_250_DP: Int = 20
    const val SPACE_300_DP: Int = 24
    const val SPACE_400_DP: Int = 32
    const val SPACE_600_DP: Int = 48
    const val SPACE_800_DP: Int = 64

    const val INLINE_TIGHT_DP: Int = 4
    const val INLINE_DEFAULT_DP: Int = 8
    const val INLINE_RELAXED_DP: Int = 12
    const val STACK_TIGHT_DP: Int = 8
    const val STACK_DEFAULT_DP: Int = 12
    const val STACK_CARD_DP: Int = 12
    const val STACK_SECTION_DP: Int = 24
    const val INSET_COMPACT_DP: Int = 12
    const val INSET_DEFAULT_DP: Int = 16
    const val INSET_SPACIOUS_DP: Int = 20

    val SPACE_025: Dp = SPACE_025_DP.dp
    val SPACE_050: Dp = SPACE_050_DP.dp
    val SPACE_100: Dp = SPACE_100_DP.dp
    val SPACE_150: Dp = SPACE_150_DP.dp
    val SPACE_200: Dp = SPACE_200_DP.dp
    val SPACE_250: Dp = SPACE_250_DP.dp
    val SPACE_300: Dp = SPACE_300_DP.dp
    val SPACE_400: Dp = SPACE_400_DP.dp
    val SPACE_600: Dp = SPACE_600_DP.dp
    val SPACE_800: Dp = SPACE_800_DP.dp

    val INLINE_TIGHT: Dp = INLINE_TIGHT_DP.dp
    val INLINE_DEFAULT: Dp = INLINE_DEFAULT_DP.dp
    val INLINE_RELAXED: Dp = INLINE_RELAXED_DP.dp
    val STACK_TIGHT: Dp = STACK_TIGHT_DP.dp
    val STACK_DEFAULT: Dp = STACK_DEFAULT_DP.dp
    val STACK_CARD: Dp = STACK_CARD_DP.dp
    val STACK_SECTION: Dp = STACK_SECTION_DP.dp
    val INSET_COMPACT: Dp = INSET_COMPACT_DP.dp
    val INSET_DEFAULT: Dp = INSET_DEFAULT_DP.dp
    val INSET_SPACIOUS: Dp = INSET_SPACIOUS_DP.dp

    fun pageMarginDp(breakpoint: OmniBreakpoint): Int = when (breakpoint) {
        OmniBreakpoint.SM -> 16
        OmniBreakpoint.MD -> 24
        OmniBreakpoint.LG -> 32
    }

    fun pageMargin(breakpoint: OmniBreakpoint): Dp = pageMarginDp(breakpoint).dp
}

/**
 * Frozen 1:1 cross-platform shape radii and hairline widths.
 */
object OmniShapeTokens {
    const val RADIUS_XS_DP: Int = 6
    const val RADIUS_COVER_DP: Int = 8
    const val RADIUS_CONTROL_DP: Int = 12
    const val RADIUS_CARD_DP: Int = 16
    const val RADIUS_SHEET_DP: Int = 24
    const val RADIUS_PILL_DP: Int = 999
    const val HAIRLINE_WIDTH_DP: Float = 0.5f
    const val BORDER_WIDTH_DP: Float = 0.75f

    val RADIUS_XS: Dp = RADIUS_XS_DP.dp
    val RADIUS_COVER: Dp = RADIUS_COVER_DP.dp
    val RADIUS_CONTROL: Dp = RADIUS_CONTROL_DP.dp
    val RADIUS_CARD: Dp = RADIUS_CARD_DP.dp
    val RADIUS_SHEET: Dp = RADIUS_SHEET_DP.dp
    val RADIUS_PILL: Dp = RADIUS_PILL_DP.dp
    val HAIRLINE_WIDTH: Dp = HAIRLINE_WIDTH_DP.dp
    val BORDER_WIDTH: Dp = BORDER_WIDTH_DP.dp
}

/**
 * Paper-and-ink surface color palette aligned 1:1 with HarmonyOS design tokens.
 */
@Immutable
data class OmniSurfacePalette(
    val isDark: Boolean,
    val paperCanvas: Color,
    val paperSurface: Color,
    val paperElevated: Color,
    val inkPrimary: Color,
    val inkSecondary: Color,
    val inkMuted: Color,
    val inkHairline: Color,
    val accent: Color,
    val danger: Color,
    val glassFill: Color,
    val glassFillFallback: Color,
    val glassStrokeTop: Color,
    val glassStrokeOuter: Color,
    val glassBlurRadiusDp: Int,
) {
    /**
     * Bridges this palette to the legacy [WeReadPalette] for gradual migration.
     */
    fun toWeReadPalette(): WeReadPalette = WeReadPalette(
        isDark = isDark,
        canvas = paperCanvas,
        surface = paperSurface,
        primaryText = inkPrimary,
        secondaryText = inkSecondary,
        hairline = inkHairline,
        accent = accent,
        controlBg = if (isDark) paperElevated else paperCanvas,
        thumbBg = if (isDark) Color(0xFF3A3D43) else paperSurface,
        danger = danger,
    )
}

val OmniLightSurfacePalette = OmniSurfacePalette(
    isDark = false,
    paperCanvas = Color(0xFFF6F5F1),
    paperSurface = Color(0xFFFFFFFF),
    paperElevated = Color(0xFFFCFBFA),
    inkPrimary = Color(0xFF1A1918),
    inkSecondary = Color(0xFF63605A),
    inkMuted = Color(0xFF98938A),
    inkHairline = Color(0x141A1918),
    accent = Color(0xFF2F80ED),
    danger = Color(0xFFDC2626),
    glassFill = Color(0xE0FCFBFA),
    glassFillFallback = Color(0xF9FCFBFA),
    glassStrokeTop = Color(0x80FFFFFF),
    glassStrokeOuter = Color(0x161A1918),
    glassBlurRadiusDp = 18,
)

val OmniDarkSurfacePalette = OmniSurfacePalette(
    isDark = true,
    paperCanvas = Color(0xFF111214),
    paperSurface = Color(0xFF1B1C20),
    paperElevated = Color(0xFF23252A),
    inkPrimary = Color(0xFFEAECEF),
    inkSecondary = Color(0xFF9296A0),
    inkMuted = Color(0xFF626670),
    inkHairline = Color(0x1AFFFFFF),
    accent = Color(0xFF2F80ED),
    danger = Color(0xFFF87171),
    glassFill = Color(0xDB1E2025),
    glassFillFallback = Color(0xF71E2025),
    glassStrokeTop = Color(0x24FFFFFF),
    glassStrokeOuter = Color(0x14FFFFFF),
    glassBlurRadiusDp = 20,
)

@Immutable
data class OmniAppThemeSpec(
    val id: String,
    val label: String,
    val tagline: String,
    val light: OmniSurfacePalette,
    val dark: OmniSurfacePalette,
)

val OMNI_APP_THEMES: List<OmniAppThemeSpec> = listOf(
    OmniAppThemeSpec(
        id = "paper",
        label = "素纸",
        tagline = "经典纸墨",
        light = OmniLightSurfacePalette,
        dark = OmniDarkSurfacePalette,
    ),
    OmniAppThemeSpec(
        id = "ivory",
        label = "暖釉",
        tagline = "羊皮琥珀",
        light = OmniSurfacePalette(
            isDark = false,
            paperCanvas = Color(0xFFF5F0E6),
            paperSurface = Color(0xFFFCF9F2),
            paperElevated = Color(0xFFFAF5EA),
            inkPrimary = Color(0xFF2B231A),
            inkSecondary = Color(0xFF706353),
            inkMuted = Color(0xFFA09281),
            inkHairline = Color(0x162B231A),
            accent = Color(0xFFB4652A),
            danger = Color(0xFFC93B2B),
            glassFill = Color(0xE6FCF9F2),
            glassFillFallback = Color(0xFAFCF9F2),
            glassStrokeTop = Color(0x8CFFFFFF),
            glassStrokeOuter = Color(0x182B231A),
            glassBlurRadiusDp = 18,
        ),
        dark = OmniSurfacePalette(
            isDark = true,
            paperCanvas = Color(0xFF161310),
            paperSurface = Color(0xFF211C18),
            paperElevated = Color(0xFF2A241E),
            inkPrimary = Color(0xFFEDE5DA),
            inkSecondary = Color(0xFFA49686),
            inkMuted = Color(0xFF716558),
            inkHairline = Color(0x1CFFE8CC),
            accent = Color(0xFFD48A4E),
            danger = Color(0xFFF87171),
            glassFill = Color(0xE0241F1A),
            glassFillFallback = Color(0xF8241F1A),
            glassStrokeTop = Color(0x28FFE8CC),
            glassStrokeOuter = Color(0x16FFE8CC),
            glassBlurRadiusDp = 20,
        ),
    ),
    OmniAppThemeSpec(
        id = "sage",
        label = "松烟青",
        tagline = "宋瓷竹青",
        light = OmniSurfacePalette(
            isDark = false,
            paperCanvas = Color(0xFFEFF4F0),
            paperSurface = Color(0xFFF9FBF9),
            paperElevated = Color(0xFFF3F8F4),
            inkPrimary = Color(0xFF1B2721),
            inkSecondary = Color(0xFF5A6D63),
            inkMuted = Color(0xFF8CA095),
            inkHairline = Color(0x141B2721),
            accent = Color(0xFF2F7A5E),
            danger = Color(0xFFD14343),
            glassFill = Color(0xE6F9FBF9),
            glassFillFallback = Color(0xFAF9FBF9),
            glassStrokeTop = Color(0x8CFFFFFF),
            glassStrokeOuter = Color(0x161B2721),
            glassBlurRadiusDp = 18,
        ),
        dark = OmniSurfacePalette(
            isDark = true,
            paperCanvas = Color(0xFF101614),
            paperSurface = Color(0xFF19221F),
            paperElevated = Color(0xFF222D29),
            inkPrimary = Color(0xFFE4EFE9),
            inkSecondary = Color(0xFF8EA59A),
            inkMuted = Color(0xFF5D7268),
            inkHairline = Color(0x1AD8F5E6),
            accent = Color(0xFF4BA882),
            danger = Color(0xFFF87171),
            glassFill = Color(0xE01A2420),
            glassFillFallback = Color(0xF81A2420),
            glassStrokeTop = Color(0x26D8F5E6),
            glassStrokeOuter = Color(0x14D8F5E6),
            glassBlurRadiusDp = 20,
        ),
    ),
    OmniAppThemeSpec(
        id = "mist",
        label = "雾岚蓝",
        tagline = "北欧冷调",
        light = OmniSurfacePalette(
            isDark = false,
            paperCanvas = Color(0xFFF0F4F8),
            paperSurface = Color(0xFFFAFBFD),
            paperElevated = Color(0xFFF4F7FB),
            inkPrimary = Color(0xFF16202E),
            inkSecondary = Color(0xFF58677B),
            inkMuted = Color(0xFF8A98AC),
            inkHairline = Color(0x1416202E),
            accent = Color(0xFF3B6FD4),
            danger = Color(0xFFDC2626),
            glassFill = Color(0xE6FAFBFD),
            glassFillFallback = Color(0xFAFAFBFD),
            glassStrokeTop = Color(0x8CFFFFFF),
            glassStrokeOuter = Color(0x1616202E),
            glassBlurRadiusDp = 18,
        ),
        dark = OmniSurfacePalette(
            isDark = true,
            paperCanvas = Color(0xFF0E131A),
            paperSurface = Color(0xFF171F2A),
            paperElevated = Color(0xFF202A38),
            inkPrimary = Color(0xFFE6EDF7),
            inkSecondary = Color(0xFF8C9BB2),
            inkMuted = Color(0xFF5D6C82),
            inkHairline = Color(0x1AD6E6FF),
            accent = Color(0xFF6094F4),
            danger = Color(0xFFF87171),
            glassFill = Color(0xE018212D),
            glassFillFallback = Color(0xF818212D),
            glassStrokeTop = Color(0x26D6E6FF),
            glassStrokeOuter = Color(0x14D6E6FF),
            glassBlurRadiusDp = 20,
        ),
    ),
    OmniAppThemeSpec(
        id = "sakura",
        label = "樱雾粉",
        tagline = "低饱和暮樱",
        light = OmniSurfacePalette(
            isDark = false,
            paperCanvas = Color(0xFFF8F2F3),
            paperSurface = Color(0xFFFFFBFD),
            paperElevated = Color(0xFFFCF6F7),
            inkPrimary = Color(0xFF2A1D21),
            inkSecondary = Color(0xFF755E65),
            inkMuted = Color(0xFFA58E95),
            inkHairline = Color(0x142A1D21),
            accent = Color(0xFFC25673),
            danger = Color(0xFFDC2626),
            glassFill = Color(0xE6FFFBFD),
            glassFillFallback = Color(0xFAFFFBFD),
            glassStrokeTop = Color(0x8CFFFFFF),
            glassStrokeOuter = Color(0x162A1D21),
            glassBlurRadiusDp = 18,
        ),
        dark = OmniSurfacePalette(
            isDark = true,
            paperCanvas = Color(0xFF181214),
            paperSurface = Color(0xFF241B1E),
            paperElevated = Color(0xFF2E2327),
            inkPrimary = Color(0xFFF3E7EA),
            inkSecondary = Color(0xFFA89198),
            inkMuted = Color(0xFF756168),
            inkHairline = Color(0x1AFFDCE6),
            accent = Color(0xFFE07A96),
            danger = Color(0xFFF87171),
            glassFill = Color(0xE0261D20),
            glassFillFallback = Color(0xF8261D20),
            glassStrokeTop = Color(0x26FFDCE6),
            glassStrokeOuter = Color(0x14FFDCE6),
            glassBlurRadiusDp = 20,
        ),
    ),
    OmniAppThemeSpec(
        id = "obsidian",
        label = "极简墨",
        tagline = "无彩黑白",
        light = OmniSurfacePalette(
            isDark = false,
            paperCanvas = Color(0xFFF4F4F5),
            paperSurface = Color(0xFFFFFFFF),
            paperElevated = Color(0xFFFAFAFA),
            inkPrimary = Color(0xFF111113),
            inkSecondary = Color(0xFF5A5A60),
            inkMuted = Color(0xFF8E8E96),
            inkHairline = Color(0x14111113),
            accent = Color(0xFF18181B),
            danger = Color(0xFFDC2626),
            glassFill = Color(0xE6FFFFFF),
            glassFillFallback = Color(0xFAFFFFFF),
            glassStrokeTop = Color(0x8CFFFFFF),
            glassStrokeOuter = Color(0x18111113),
            glassBlurRadiusDp = 18,
        ),
        dark = OmniSurfacePalette(
            isDark = true,
            paperCanvas = Color(0xFF09090B),
            paperSurface = Color(0xFF161619),
            paperElevated = Color(0xFF202024),
            inkPrimary = Color(0xFFF4F4F5),
            inkSecondary = Color(0xFF9B9BA3),
            inkMuted = Color(0xFF686870),
            inkHairline = Color(0x1CFFFFFF),
            accent = Color(0xFFE4E4E7),
            danger = Color(0xFFF87171),
            glassFill = Color(0xE018181B),
            glassFillFallback = Color(0xF818181B),
            glassStrokeTop = Color(0x28FFFFFF),
            glassStrokeOuter = Color(0x16FFFFFF),
            glassBlurRadiusDp = 20,
        ),
    ),
)

object OmniGlobalThemeHolder {
    @Volatile
    var activeThemeId: String = "paper"
}

fun resolveAppThemeSpec(themeId: String?): OmniAppThemeSpec =
    OMNI_APP_THEMES.firstOrNull { it.id == themeId } ?: OMNI_APP_THEMES.first()

fun omniSurfacePalette(
    isDark: Boolean,
    themeId: String = OmniGlobalThemeHolder.activeThemeId,
): OmniSurfacePalette {
    val spec = resolveAppThemeSpec(themeId)
    return if (isDark) spec.dark else spec.light
}

/**
 * Resolved frosted glass surface style derived deterministically from a reader background hex.
 */
@Immutable
data class OmniGlassStyle(
    val fillHex: String,
    val fillFallbackHex: String,
    val strokeTopHex: String,
    val strokeOuterHex: String,
    val inkPrimaryHex: String,
    val inkSecondaryHex: String,
    val fill: Color,
    val fillFallback: Color,
    val strokeTop: Color,
    val strokeOuter: Color,
    val inkPrimary: Color,
    val inkSecondary: Color,
    val blurRadiusDp: Int,
    val isDark: Boolean,
)

private const val FALLBACK_LIGHT_BG_RGB: Int = 0xF6F5F1
private const val FALLBACK_DARK_BG_RGB: Int = 0x1B1C20
private const val LIGHT_BLEND_RGB: Int = 0xFFFFFF
private const val DARK_BLEND_RGB: Int = 0x2A2C32
private const val INK_DARK_PRIMARY_RGB: Int = 0x1A1918
private const val INK_LIGHT_PRIMARY_RGB: Int = 0xEAECEF
private const val INK_DARK_SECONDARY_RGB: Int = 0x63605A
private const val INK_DARK_SECONDARY_HIGH_RGB: Int = 0x45423D
private const val INK_LIGHT_SECONDARY_RGB: Int = 0xA4A8B2
private const val INK_LIGHT_SECONDARY_HIGH_RGB: Int = 0xC5C8D0
private const val WCAG_AA_NORMAL_TEXT: Double = 4.5

/**
 * Resolves a frosted glass overlay style anchored to the active reader page background.
 * Accepts `#RGB`, `#RRGGBB`, or `#AARRGGBB`; invalid values fall back to the default surface color.
 */
fun resolveReaderGlassStyle(bgHex: String, isDark: Boolean): OmniGlassStyle {
    val fallbackRgb = if (isDark) FALLBACK_DARK_BG_RGB else FALLBACK_LIGHT_BG_RGB
    val bgRgb = parseRgbHexOrDefault(bgHex, fallbackRgb)

    val fillRgb = if (isDark) {
        blendRgb(bgRgb, 0.84, DARK_BLEND_RGB, 0.16)
    } else {
        blendRgb(bgRgb, 0.88, LIGHT_BLEND_RGB, 0.12)
    }

    val fillAlpha = if (isDark) 0xDB else 0xE0
    val fillFallbackAlpha = if (isDark) 0xF7 else 0xF9
    val strokeTopArgb = if (isDark) 0x24FFFFFF else 0x80FFFFFF.toInt()
    val strokeOuterArgb = if (isDark) 0x14FFFFFF else 0x161A1918
    val strokeTopHex = if (isDark) "#24FFFFFF" else "#80FFFFFF"
    val strokeOuterHex = if (isDark) "#14FFFFFF" else "#161A1918"
    val blurRadiusDp = if (isDark) 20 else 18

    val darkContrast = wcagContrastRatio(INK_DARK_PRIMARY_RGB, fillRgb)
    val lightContrast = wcagContrastRatio(INK_LIGHT_PRIMARY_RGB, fillRgb)
    val primaryRgb = if (darkContrast >= lightContrast) INK_DARK_PRIMARY_RGB else INK_LIGHT_PRIMARY_RGB
    val secondaryRgb = if (primaryRgb == INK_DARK_PRIMARY_RGB) {
        if (wcagContrastRatio(INK_DARK_SECONDARY_RGB, fillRgb) >= WCAG_AA_NORMAL_TEXT) {
            INK_DARK_SECONDARY_RGB
        } else {
            INK_DARK_SECONDARY_HIGH_RGB
        }
    } else {
        if (wcagContrastRatio(INK_LIGHT_SECONDARY_RGB, fillRgb) >= WCAG_AA_NORMAL_TEXT) {
            INK_LIGHT_SECONDARY_RGB
        } else {
            INK_LIGHT_SECONDARY_HIGH_RGB
        }
    }

    val fillArgb = packArgb(fillAlpha, fillRgb)
    val fillFallbackArgb = packArgb(fillFallbackAlpha, fillRgb)

    return OmniGlassStyle(
        fillHex = formatArgbHex(fillAlpha, fillRgb),
        fillFallbackHex = formatArgbHex(fillFallbackAlpha, fillRgb),
        strokeTopHex = strokeTopHex,
        strokeOuterHex = strokeOuterHex,
        inkPrimaryHex = formatRgbHex(primaryRgb),
        inkSecondaryHex = formatRgbHex(secondaryRgb),
        fill = Color(fillArgb),
        fillFallback = Color(fillFallbackArgb),
        strokeTop = Color(strokeTopArgb),
        strokeOuter = Color(strokeOuterArgb),
        inkPrimary = Color(packArgb(0xFF, primaryRgb)),
        inkSecondary = Color(packArgb(0xFF, secondaryRgb)),
        blurRadiusDp = blurRadiusDp,
        isDark = isDark,
    )
}

/**
 * Computes the WCAG 2.x relative luminance for an opaque 24-bit sRGB color (`0xRRGGBB`).
 */
fun wcagRelativeLuminance(rgb: Int): Double {
    val r = srgbChannelToLinear((rgb shr 16) and 0xFF)
    val g = srgbChannelToLinear((rgb shr 8) and 0xFF)
    val b = srgbChannelToLinear(rgb and 0xFF)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

/**
 * Computes the WCAG 2.x contrast ratio (1.0..21.0) between two opaque 24-bit sRGB colors.
 */
fun wcagContrastRatio(rgbA: Int, rgbB: Int): Double {
    val lumA = wcagRelativeLuminance(rgbA)
    val lumB = wcagRelativeLuminance(rgbB)
    val lighter = maxOf(lumA, lumB)
    val darker = minOf(lumA, lumB)
    return (lighter + 0.05) / (darker + 0.05)
}

private fun srgbChannelToLinear(channel: Int): Double {
    val normalized = channel.coerceIn(0, 255) / 255.0
    return if (normalized <= 0.04045) {
        normalized / 12.92
    } else {
        ((normalized + 0.055) / 1.055).pow(2.4)
    }
}

private val HEX_PATTERN = Regex("^[0-9a-fA-F]+$")

private fun parseRgbHexOrDefault(raw: String, fallbackRgb: Int): Int {
    val cleaned = raw.trim().removePrefix("#")
    if (!HEX_PATTERN.matches(cleaned)) {
        return fallbackRgb and 0xFFFFFF
    }
    return when (cleaned.length) {
        3 -> {
            val r = cleaned[0].digitToIntOrNull(16) ?: return fallbackRgb and 0xFFFFFF
            val g = cleaned[1].digitToIntOrNull(16) ?: return fallbackRgb and 0xFFFFFF
            val b = cleaned[2].digitToIntOrNull(16) ?: return fallbackRgb and 0xFFFFFF
            ((r * 17) shl 16) or ((g * 17) shl 8) or (b * 17)
        }

        6 -> cleaned.toIntOrNull(16)?.and(0xFFFFFF) ?: (fallbackRgb and 0xFFFFFF)
        8 -> {
            val argb = cleaned.toLongOrNull(16) ?: return fallbackRgb and 0xFFFFFF
            (argb and 0xFFFFFFL).toInt()
        }

        else -> fallbackRgb and 0xFFFFFF
    }
}

private fun blendRgb(rgbA: Int, weightA: Double, rgbB: Int, weightB: Double): Int {
    val r = (((rgbA shr 16) and 0xFF) * weightA + ((rgbB shr 16) and 0xFF) * weightB)
        .roundToInt()
        .coerceIn(0, 255)
    val g = (((rgbA shr 8) and 0xFF) * weightA + ((rgbB shr 8) and 0xFF) * weightB)
        .roundToInt()
        .coerceIn(0, 255)
    val b = ((rgbA and 0xFF) * weightA + (rgbB and 0xFF) * weightB)
        .roundToInt()
        .coerceIn(0, 255)
    return (r shl 16) or (g shl 8) or b
}

private fun packArgb(alpha: Int, rgb: Int): Int =
    ((alpha and 0xFF) shl 24) or (rgb and 0xFFFFFF)

private fun formatArgbHex(alpha: Int, rgb: Int): String =
    String.format(Locale.ROOT, "#%02X%06X", alpha and 0xFF, rgb and 0xFFFFFF)

private fun formatRgbHex(rgb: Int): String =
    String.format(Locale.ROOT, "#%06X", rgb and 0xFFFFFF)

enum class SettingsSubPageTransitionMode {
    NONE,
    SPLIT_FADE,
    STACK_PUSH,
}

enum class BookMorphOrigin {
    HERO,
    GRID,
    LIST,
    EXPLORE,
}

/**
 * Frozen 1:1 cross-platform motion physics and reduced-motion fallbacks.
 */
object OmniMotion {
    const val PRESS_SCALE: Float = 0.97f
    const val PRESS_SPRING_DAMPING: Float = 0.72f
    const val PRESS_SPRING_STIFFNESS: Float = 520f
    const val PILL_SLIDE_DAMPING: Float = 0.78f
    const val PILL_SLIDE_STIFFNESS: Float = 460f
    const val SHEET_ENTER_MS: Int = 240
    const val SHEET_EXIT_MS: Int = 180
    const val MICRO_MS: Int = 120
    const val NUMBER_ROLL_MS: Int = 180
    const val TAB_SWITCH_MS: Int = 180
    const val TAB_SHIFT_DP: Int = 10
    const val PAGE_PUSH_ENTER_MS: Int = 240
    const val PAGE_PUSH_EXIT_MS: Int = 180
    const val PAGE_PARALLAX_RATIO: Float = 0.25f
    const val SPLIT_DETAIL_SHIFT_DP: Int = 6
    const val DIALOG_ENTER_SCALE: Float = 0.95f
    const val BOOK_MORPH_DAMPING: Float = 0.95f
    const val BOOK_MORPH_STIFFNESS: Float = 380f
    const val BOOK_MORPH_FADE_MS: Int = 220
    const val BOOK_OPENING_OVERLAY_DELAY_MS: Int = 180
    const val SHELF_BG_DEPTH_SCALE: Float = 0.97f
    const val NAV_CHROME_EXIT_SHIFT_DP: Int = 24
    const val HUD_SPRING_DAMPING: Float = 0.94f
    const val HUD_SPRING_STIFFNESS: Float = 420f

    fun resolveBookMorphKey(bookId: String): String = "omni_book_cover_$bookId"

    /**
     * Scoped morph origin gate ensuring at most ONE bookshelf/explore slot on screen
     * claims `resolveBookMorphKey(bookId)` at any moment, preventing duplicate key collisions
     * across Hero, Grid, List, and Explore cards.
     */
    fun shouldAttachBookMorphKey(
        bookId: String,
        activeBookId: String?,
        targetOrigin: BookMorphOrigin?,
        slotOrigin: BookMorphOrigin,
        reduceMotion: Boolean,
    ): Boolean {
        if (reduceMotion || bookId.isBlank()) {
            return false
        }
        if (!activeBookId.isNullOrBlank() && activeBookId == bookId && targetOrigin != null) {
            return slotOrigin == targetOrigin
        }
        return slotOrigin == BookMorphOrigin.GRID
    }

    fun resolveEffectiveReduceMotion(
        userPreference: Boolean,
        systemAnimationsDisabled: Boolean,
    ): Boolean = userPreference || systemAnimationsDisabled

    fun resolveMotionDurationMs(baseMs: Int, reduceMotion: Boolean): Int =
        if (reduceMotion) 0 else baseMs.coerceAtLeast(0)

    fun resolvePressScale(pressed: Boolean, reduceMotion: Boolean): Float =
        if (pressed && !reduceMotion) PRESS_SCALE else 1.0f

    fun resolveTabSlideDirection(fromIndex: Int, toIndex: Int, reduceMotion: Boolean): Int {
        if (reduceMotion || fromIndex == toIndex) {
            return 0
        }
        return if (toIndex > fromIndex) 1 else -1
    }

    fun resolveSubPageTransitionMode(
        isSplitPane: Boolean,
        reduceMotion: Boolean,
    ): SettingsSubPageTransitionMode {
        if (reduceMotion) {
            return SettingsSubPageTransitionMode.NONE
        }
        return if (isSplitPane) {
            SettingsSubPageTransitionMode.SPLIT_FADE
        } else {
            SettingsSubPageTransitionMode.STACK_PUSH
        }
    }

    fun resolveDialogEnterScale(reduceMotion: Boolean): Float =
        if (reduceMotion) 1.0f else DIALOG_ENTER_SCALE
}

/**
 * Effective reduced-motion state (user preference OR system animator scale == 0).
 * Uses dynamic `compositionLocalOf` so toggling in Settings immediately recomposes
 * all consumers even across `AnimatedContent` and Compose Strong Skipping boundaries.
 */
val LocalOmniReduceMotion = compositionLocalOf { false }

/**
 * Explicit user preference for reduced motion (excluding system override) and setter.
 */
val LocalOmniReduceMotionPreference = compositionLocalOf { false }
val LocalOmniSetReduceMotionPreference = staticCompositionLocalOf<(Boolean) -> Unit> { {} }
