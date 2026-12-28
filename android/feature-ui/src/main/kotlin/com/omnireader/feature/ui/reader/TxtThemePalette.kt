package com.omnireader.feature.ui.reader

import androidx.compose.ui.graphics.Color
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.normalizeHex6
import com.omnireader.core.model.resolveActiveCustomTheme
import kotlin.math.roundToInt

enum class PageTurnMode(val wireValue: String, val label: String) {
    SLIDE("slide", "平移"),
    SIMULATION("simulation", "仿真"),
    SCROLL("scroll", "滚动"),
    NONE("none", "无动画");

    companion object {
        fun fromWireValue(raw: String): PageTurnMode {
            if (raw.equals("cover", ignoreCase = true)) return SLIDE
            return entries.firstOrNull { it.wireValue.equals(raw, ignoreCase = true) } ?: SLIDE
        }
    }
}

enum class TxtThemePalette(
    val wireValue: String,
    val label: String,
    val bgInt: Int,
    val textInt: Int,
    val metaInt: Int,
    val dividerInt: Int,
    val backHighlightInt: Int,
    val backBaseInt: Int,
) {
    LIGHT(
        wireValue = "light",
        label = "浅色",
        bgInt = 0xFFFFFFFF.toInt(),
        textInt = 0xFF1F1F1F.toInt(),
        metaInt = 0xFF8A8D93.toInt(),
        dividerInt = 0xFFE5E7EB.toInt(),
        backHighlightInt = 0xFFF9FAFB.toInt(),
        backBaseInt = 0xFFE5E7EB.toInt(),
    ),
    SEPIA(
        wireValue = "sepia",
        label = "护眼",
        bgInt = 0xFFF5EFE4.toInt(),
        textInt = 0xFF2C261E.toInt(),
        metaInt = 0xFF8A7F6E.toInt(),
        dividerInt = 0xFFDCD3C4.toInt(),
        backHighlightInt = 0xFFFAF6EE.toInt(),
        backBaseInt = 0xFFEBE2D3.toInt(),
    ),
    GREEN(
        wireValue = "green",
        label = "浅绿",
        bgInt = 0xFFCBE6CE.toInt(),
        textInt = 0xFF1E2E22.toInt(),
        metaInt = 0xFF5E7563.toInt(),
        dividerInt = 0xFFB4D4B8.toInt(),
        backHighlightInt = 0xFFD9EEDC.toInt(),
        backBaseInt = 0xFFBDDABD.toInt(),
    ),
    DARK(
        wireValue = "dark",
        label = "深色",
        bgInt = 0xFF191A1C.toInt(),
        textInt = 0xFFA6AAB0.toInt(),
        metaInt = 0xFF6C6F76.toInt(),
        dividerInt = 0xFF2B2D30.toInt(),
        backHighlightInt = 0xFF242629.toInt(),
        backBaseInt = 0xFF1E2023.toInt(),
    );

    val composeBg: Color get() = Color(bgInt)

    companion object {
        fun fromWireValue(raw: String): TxtThemePalette =
            entries.firstOrNull { it.wireValue.equals(raw, ignoreCase = true) } ?: SEPIA
    }
}

data class ResolvedTxtThemeColors(
    val wireValue: String,
    val bgInt: Int,
    val textInt: Int,
    val metaInt: Int,
    val dividerInt: Int,
    val backHighlightInt: Int,
    val backBaseInt: Int,
    val isDark: Boolean,
)

private fun blendColorInt(base: Int, overlay: Int, alphaFraction: Float): Int {
    val t = alphaFraction.coerceIn(0f, 1f)
    val br = (base ushr 16) and 0xFF
    val bg = (base ushr 8) and 0xFF
    val bb = base and 0xFF
    val or = (overlay ushr 16) and 0xFF
    val og = (overlay ushr 8) and 0xFF
    val ob = overlay and 0xFF
    val r = (br + (or - br) * t).roundToInt().coerceIn(0, 255)
    val g = (bg + (og - bg) * t).roundToInt().coerceIn(0, 255)
    val b = (bb + (ob - bb) * t).roundToInt().coerceIn(0, 255)
    return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
}

internal fun parseHex6ColorOrFallback(raw: String, fallback: Int): Int {
    val norm = normalizeHex6(raw, "")
    if (norm.length != 7 || !norm.startsWith("#")) return fallback
    val rgb = norm.substring(1).toIntOrNull(16) ?: return fallback
    return (0xFF shl 24) or (rgb and 0xFFFFFF)
}

fun resolveTxtThemeColorsForPalette(
    palette: TxtThemePalette,
    customTheme: CustomThemeRecord?,
): ResolvedTxtThemeColors {
    if (customTheme == null || customTheme.deleted) {
        return ResolvedTxtThemeColors(
            wireValue = palette.wireValue,
            bgInt = palette.bgInt,
            textInt = palette.textInt,
            metaInt = palette.metaInt,
            dividerInt = palette.dividerInt,
            backHighlightInt = palette.backHighlightInt,
            backBaseInt = palette.backBaseInt,
            isDark = palette == TxtThemePalette.DARK,
        )
    }
    val bgInt = parseHex6ColorOrFallback(customTheme.backgroundHex, TxtThemePalette.SEPIA.bgInt)
    val textInt = parseHex6ColorOrFallback(customTheme.textHex, TxtThemePalette.SEPIA.textInt)
    val metaInt = parseHex6ColorOrFallback(customTheme.secondaryTextHex, TxtThemePalette.SEPIA.metaInt)
    val dividerInt = blendColorInt(bgInt, metaInt, 0.28f)
    val backHighlightInt = if (customTheme.isDark) {
        blendColorInt(bgInt, 0xFFFFFFFF.toInt(), 0.08f)
    } else {
        blendColorInt(bgInt, 0xFFFFFFFF.toInt(), 0.25f)
    }
    val backBaseInt = if (customTheme.isDark) {
        blendColorInt(bgInt, 0xFF000000.toInt(), 0.14f)
    } else {
        blendColorInt(bgInt, 0xFF000000.toInt(), 0.07f)
    }
    return ResolvedTxtThemeColors(
        wireValue = "custom:${customTheme.themeId}",
        bgInt = bgInt,
        textInt = textInt,
        metaInt = metaInt,
        dividerInt = dividerInt,
        backHighlightInt = backHighlightInt,
        backBaseInt = backBaseInt,
        isDark = customTheme.isDark,
    )
}

fun resolveTxtThemeColors(
    themeWire: String,
    customThemes: List<CustomThemeRecord>,
): ResolvedTxtThemeColors {
    val matchedCustom = resolveActiveCustomTheme(themeWire, customThemes)
    val fallbackPalette = TxtThemePalette.fromWireValue(themeWire)
    return resolveTxtThemeColorsForPalette(fallbackPalette, matchedCustom)
}

internal fun customThemeSignature(custom: CustomThemeRecord?): String {
    if (custom == null || custom.deleted) return ""
    return "${custom.themeId}|${custom.backgroundHex}|${custom.textHex}|${custom.secondaryTextHex}|${custom.accentHex}|${custom.isDark}"
}

private const val BUILT_IN_PRESET_PREFIX = "preset_"

val BUILT_IN_EDITORIAL_PRESET_THEMES: List<CustomThemeRecord> = listOf(
    CustomThemeRecord(
        themeId = "preset_mist_blue",
        name = "烟雨青",
        backgroundHex = "#E6EEF6",
        textHex = "#1E2B3A",
        secondaryTextHex = "#5B6D82",
        accentHex = "#2E6DA4",
        isDark = false,
        updatedAt = 1L,
    ),
    CustomThemeRecord(
        themeId = "preset_blossom",
        name = "樱雾粉",
        backgroundHex = "#F8ECEE",
        textHex = "#3A2529",
        secondaryTextHex = "#84636A",
        accentHex = "#B84B66",
        isDark = false,
        updatedAt = 1L,
    ),
    CustomThemeRecord(
        themeId = "preset_eink",
        name = "墨水屏",
        backgroundHex = "#E5E5E0",
        textHex = "#1C1C1A",
        secondaryTextHex = "#5E5E58",
        accentHex = "#3A3A36",
        isDark = false,
        updatedAt = 1L,
    ),
    CustomThemeRecord(
        themeId = "preset_nord_night",
        name = "星夜蓝",
        backgroundHex = "#1B2433",
        textHex = "#D4DCE8",
        secondaryTextHex = "#8494AB",
        accentHex = "#6FA3E8",
        isDark = true,
        updatedAt = 1L,
    ),
)

fun isBuiltInPresetThemeId(themeId: String): Boolean =
    themeId.startsWith(BUILT_IN_PRESET_PREFIX)

fun mergeBuiltInAndUserCustomThemes(userThemes: List<CustomThemeRecord>): List<CustomThemeRecord> {
    val userOnly = userThemes.filter { !it.deleted && !isBuiltInPresetThemeId(it.themeId) }
    return BUILT_IN_EDITORIAL_PRESET_THEMES + userOnly
}
