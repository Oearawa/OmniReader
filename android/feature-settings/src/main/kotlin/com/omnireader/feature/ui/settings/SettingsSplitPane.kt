package com.omnireader.feature.ui.settings

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.ChineseScriptConverter
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.LocalOmniReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalOmniSetReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OMNI_APP_THEMES
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.SettingsSubPageTransitionMode
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg

enum class SettingsSplitCategory {
    READING_INTERACTION,
    APPEARANCE_LAYOUT,
    FEATURE_MODULES,
    SOURCES_CONTENT,
    SYNC_BACKUP_NOTES,
    STATS_STORAGE_ABOUT,
    SUPPORT_AUTHOR,
}

fun SettingsSplitCategory.toSettingsSubPage(): SettingsSubPage = when (this) {
    SettingsSplitCategory.READING_INTERACTION -> SettingsSubPage.READING_INTERACTION
    SettingsSplitCategory.APPEARANCE_LAYOUT -> SettingsSubPage.APPEARANCE_LAYOUT
    SettingsSplitCategory.FEATURE_MODULES -> SettingsSubPage.FEATURE_MODULES
    SettingsSplitCategory.SOURCES_CONTENT -> SettingsSubPage.NONE
    SettingsSplitCategory.SYNC_BACKUP_NOTES -> SettingsSubPage.WEBDAV_SYNC
    SettingsSplitCategory.STATS_STORAGE_ABOUT -> SettingsSubPage.STATS_STORAGE_ABOUT
    SettingsSplitCategory.SUPPORT_AUTHOR -> SettingsSubPage.SUPPORT_AUTHOR
}

fun SettingsSubPage.toSplitCategoryOrNull(): SettingsSplitCategory? = when (this) {
    SettingsSubPage.NONE -> null
    SettingsSubPage.READING_INTERACTION -> SettingsSplitCategory.READING_INTERACTION
    SettingsSubPage.APPEARANCE_LAYOUT -> SettingsSplitCategory.APPEARANCE_LAYOUT
    SettingsSubPage.FEATURE_MODULES -> SettingsSplitCategory.FEATURE_MODULES
    SettingsSubPage.WEBDAV_SYNC -> SettingsSplitCategory.SYNC_BACKUP_NOTES
    SettingsSubPage.STATS_STORAGE_ABOUT -> SettingsSplitCategory.STATS_STORAGE_ABOUT
    SettingsSubPage.SUPPORT_AUTHOR -> SettingsSplitCategory.SUPPORT_AUTHOR
}

fun SettingsSplitCategory.displayTitle(syncAndBackupEnabled: Boolean = true): String = when (this) {
    SettingsSplitCategory.READING_INTERACTION -> "阅读与交互"
    SettingsSplitCategory.APPEARANCE_LAYOUT -> "外观与排版"
    SettingsSplitCategory.FEATURE_MODULES -> "功能模块"
    SettingsSplitCategory.SOURCES_CONTENT -> "扩展书库"
    SettingsSplitCategory.SYNC_BACKUP_NOTES -> if (syncAndBackupEnabled) "同步与备份" else "笔记与传书"
    SettingsSplitCategory.STATS_STORAGE_ABOUT -> "统计与关于"
    SettingsSplitCategory.SUPPORT_AUTHOR -> "支持作者"
}

@Composable
fun SettingsCategoryNavRail(
    activeCategory: SettingsSplitCategory,
    overview: SettingsOverviewStats,
    readerSettings: ReaderSettings,
    webDavConfigured: Boolean,
    cacheSizeLabel: String,
    appVersionLabel: String,
    onSelectCategory: (SettingsSplitCategory) -> Unit,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val fm = readerSettings.featureModules

    Column(
        modifier = modifier
            .fillMaxHeight()
            .background(surfacePal.paperCanvas)
            .navigationBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(
                horizontal = OmniSpacingTokens.INSET_COMPACT,
                vertical = OmniSpacingTokens.INSET_DEFAULT,
            ),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
    ) {
        Text(
            text = "设置",
            color = surfacePal.inkPrimary,
            fontSize = 22.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(
                horizontal = OmniSpacingTokens.SPACE_100,
                vertical = OmniSpacingTokens.SPACE_050,
            ),
        )

        SettingsCategoryNavItem(
            icon = WeReadIconName.BOOK_OPEN,
            title = "阅读与交互",
            selected = activeCategory == SettingsSplitCategory.READING_INTERACTION,
            onClick = { onSelectCategory(SettingsSplitCategory.READING_INTERACTION) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.MOON,
            title = "外观与排版",
            selected = activeCategory == SettingsSplitCategory.APPEARANCE_LAYOUT,
            onClick = { onSelectCategory(SettingsSplitCategory.APPEARANCE_LAYOUT) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.SLIDERS,
            title = "功能模块",
            selected = activeCategory == SettingsSplitCategory.FEATURE_MODULES,
            onClick = { onSelectCategory(SettingsSplitCategory.FEATURE_MODULES) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.SYNC,
            title = if (fm.syncAndBackupEnabled) "同步与备份" else "笔记与传书",
            selected = activeCategory == SettingsSplitCategory.SYNC_BACKUP_NOTES,
            onClick = { onSelectCategory(SettingsSplitCategory.SYNC_BACKUP_NOTES) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.INFO,
            title = "统计与关于",
            selected = activeCategory == SettingsSplitCategory.STATS_STORAGE_ABOUT,
            onClick = { onSelectCategory(SettingsSplitCategory.STATS_STORAGE_ABOUT) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.HEART,
            title = "支持作者",
            selected = activeCategory == SettingsSplitCategory.SUPPORT_AUTHOR,
            onClick = { onSelectCategory(SettingsSplitCategory.SUPPORT_AUTHOR) },
        )
    }
}

@Composable
private fun SettingsCategoryNavItem(
    icon: WeReadIconName,
    title: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL)
    val bgColor = if (selected) weReadAccentSoftBg(pal) else Color.Transparent
    val borderColor = if (selected) surfacePal.accent.copy(alpha = 0.28f) else Color.Transparent

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(bgColor)
            .border(OmniShapeTokens.HAIRLINE_WIDTH, borderColor, shape)
            .clickable(role = Role.Tab, onClick = onClick)
            .padding(
                horizontal = OmniSpacingTokens.INSET_COMPACT,
                vertical = 11.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
    ) {
        WeReadLineIcon(
            name = icon,
            tint = if (selected) surfacePal.accent else surfacePal.inkSecondary,
            size = 18.dp,
        )
        Text(
            text = title,
            color = if (selected) surfacePal.accent else surfacePal.inkPrimary,
            fontSize = 14.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SettingsSegmentedPillsBlock(
    title: String,
    subtitle: String? = null,
    options: List<Pair<String, String>>,
    selectedKey: String,
    onSelect: (String) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val pillShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = OmniSpacingTokens.INSET_COMPACT,
            ),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = surfacePal.inkPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    color = surfacePal.inkSecondary,
                    fontSize = 12.sp,
                )
            }
        }
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
        ) {
            options.forEach { (key, label) ->
                val active = key == selectedKey
                Box(
                    modifier = Modifier
                        .clip(pillShape)
                        .background(if (active) surfacePal.accent else surfacePal.paperElevated)
                        .border(
                            width = OmniShapeTokens.HAIRLINE_WIDTH,
                            color = if (active) surfacePal.accent else surfacePal.inkHairline,
                            shape = pillShape,
                        )
                        .clickable(role = Role.RadioButton) { onSelect(key) }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = label,
                        color = if (active) Color.White else surfacePal.inkPrimary,
                        fontSize = 13.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

@Composable
fun SettingsSplitDetailPane(
    activeCategory: SettingsSplitCategory,
    overview: SettingsOverviewStats,
    readerSettings: ReaderSettings,
    replaceRuleCount: Int,
    cacheSizeLabel: String,
    appVersionLabel: String,
    onUpdateSettings: (ReaderSettings) -> Unit,
    onOpenReadingStats: () -> Unit,
    onOpenReplaceRules: () -> Unit,
    onOpenOpdsCatalog: () -> Unit,
    onOpenLanTransfer: () -> Unit,
    onOpenAllNotes: () -> Unit,
    onExportAllNotes: () -> Unit,
    onClearCache: () -> Unit,
    onOpenSupportAuthorBrowser: () -> Unit = {},
    onCopySupportAuthorLink: () -> Unit = {},
    renderWebDavBody: @Composable ((@Composable () -> Unit)?) -> Unit,
    modifier: Modifier = Modifier,
    showHeader: Boolean = true,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val reduceMotion = LocalOmniReduceMotion.current
    val transitionMode = OmniMotion.resolveSubPageTransitionMode(
        isSplitPane = true,
        reduceMotion = reduceMotion,
    )
    val detailMs = OmniMotion.resolveMotionDurationMs(OmniMotion.TAB_SWITCH_MS, reduceMotion)
    val liftPx = with(LocalDensity.current) { OmniMotion.SPLIT_DETAIL_SHIFT_DP.dp.roundToPx() }

    AnimatedContent(
        targetState = activeCategory,
        label = "settings_split_detail_transition",
        transitionSpec = {
            if (transitionMode != SettingsSubPageTransitionMode.SPLIT_FADE || detailMs == 0 || initialState == targetState) {
                (EnterTransition.None togetherWith ExitTransition.None)
                    .using(SizeTransform(clip = true))
            } else {
                (fadeIn(animationSpec = tween(durationMillis = detailMs, easing = FastOutSlowInEasing)) +
                    slideInVertically(
                        animationSpec = tween(durationMillis = detailMs, easing = FastOutSlowInEasing),
                        initialOffsetY = { liftPx },
                    )).togetherWith(
                    fadeOut(animationSpec = tween(durationMillis = detailMs, easing = FastOutSlowInEasing)),
                ).using(SizeTransform(clip = true))
            }
        },
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas)
            .displayCutoutPadding()
            .navigationBarsPadding(),
    ) { category ->
        when (category) {
            SettingsSplitCategory.READING_INTERACTION -> {
                SplitDetailScrollColumn(title = if (showHeader) "阅读与交互" else "") {
                    SettingsCard {
                        SettingsSegmentedPillsBlock(
                            title = "翻页方式",
                            options = listOf(
                                "simulation" to "仿真翻页",
                                "slide" to "平移翻页",
                                "scroll" to "上下滚动",
                                "none" to "无动画",
                            ),
                            selectedKey = readerSettings.pageTurnMode,
                            onSelect = { mode ->
                                onUpdateSettings(readerSettings.copy(pageTurnMode = mode))
                            },
                        )
                        SettingsRowDivider()
                        val normalizedPreset = when (readerSettings.tapZonePreset.lowercase()) {
                            "left_next" -> "left_next"
                            "right_hand" -> "right_hand"
                            else -> "default"
                        }
                        SettingsSegmentedPillsBlock(
                            title = "点击翻页区域",
                            options = listOf(
                                "default" to "默认三区",
                                "left_next" to "左侧下一页",
                                "right_hand" to "右手单手",
                            ),
                            selectedKey = normalizedPreset,
                            onSelect = { nextPreset ->
                                val nextGrid = ReaderUxHelpers.resolveTapZonePresetGrid(nextPreset)
                                onUpdateSettings(
                                    readerSettings.copy(
                                        tapZonePreset = nextPreset,
                                        nineGridTapActions = nextGrid,
                                        leftTapNextPage = nextPreset == "left_next",
                                    ),
                                )
                            },
                        )
                        SettingsRowDivider()
                        SettingsSegmentedPillsBlock(
                            title = "预加载章节数",
                            options = listOf(
                                "0" to "关闭",
                                "3" to "后 3 章",
                                "5" to "后 5 章",
                                "10" to "后 10 章",
                                "20" to "后 20 章",
                            ),
                            selectedKey = "${readerSettings.preloadChapterCount.coerceIn(0, 20)}",
                            onSelect = { key ->
                                val count = key.toIntOrNull() ?: 5
                                onUpdateSettings(readerSettings.copy(preloadChapterCount = count))
                            },
                        )
                        SettingsRowDivider()
                        val safeAutoSec = ReaderUxHelpers.clampAutoTurnIntervalSec(readerSettings.autoTurnIntervalSec)
                        SettingsSegmentedPillsBlock(
                            title = "自动翻页间隔",
                            options = listOf(
                                "0" to "关闭",
                                "5" to "5 秒",
                                "10" to "10 秒",
                                "15" to "15 秒",
                                "25" to "25 秒",
                            ),
                            selectedKey = "$safeAutoSec",
                            onSelect = { key ->
                                val sec = key.toIntOrNull() ?: 0
                                onUpdateSettings(readerSettings.copy(autoTurnIntervalSec = sec))
                            },
                        )
                    }

                    SettingsGroupHeader("实体键与屏幕")
                    SettingsCard {
                        SettingsSwitchRow(
                            icon = WeReadIconName.SUN,
                            title = "阅读时不自动锁屏",
                            checked = readerSettings.keepScreenOn,
                            onCheckedChange = { onUpdateSettings(readerSettings.copy(keepScreenOn = it)) },
                        )
                        SettingsRowDivider()
                        SettingsSwitchRow(
                            icon = WeReadIconName.SLIDERS,
                            title = "使用音量键翻页",
                            checked = readerSettings.volumeKeyTurn,
                            onCheckedChange = { onUpdateSettings(readerSettings.copy(volumeKeyTurn = it)) },
                        )
                        if (readerSettings.volumeKeyTurn) {
                            SettingsRowDivider()
                            SettingsSwitchRow(
                                icon = WeReadIconName.SLIDERS,
                                title = "反转音量键方向",
                                checked = readerSettings.volumeKeyInvert,
                                onCheckedChange = { onUpdateSettings(readerSettings.copy(volumeKeyInvert = it)) },
                            )
                        }
                        SettingsRowDivider()
                        SettingsSwitchRow(
                            icon = WeReadIconName.CHEVRON_RIGHT,
                            title = "点击左侧翻到下一页",
                            checked = readerSettings.leftTapNextPage,
                            onCheckedChange = { enabled ->
                                val nextPreset = if (enabled) "left_next" else "default"
                                onUpdateSettings(
                                    readerSettings.copy(
                                        leftTapNextPage = enabled,
                                        tapZonePreset = nextPreset,
                                        nineGridTapActions = "",
                                    ),
                                )
                            },
                        )
                    }
                }
            }

            SettingsSplitCategory.APPEARANCE_LAYOUT -> {
                SplitDetailScrollColumn(title = if (showHeader) "外观与排版" else "") {
                    SettingsCard {
                        SettingsSegmentedPillsBlock(
                            title = "深色模式",
                            options = listOf(
                                "system" to "跟随系统",
                                "light" to "浅色",
                                "dark" to "深色",
                            ),
                            selectedKey = readerSettings.darkMode,
                            onSelect = { mode ->
                                onUpdateSettings(readerSettings.copy(darkMode = mode))
                            },
                        )
                        SettingsRowDivider()
                        GlobalAppThemePickerBlock(
                            selectedThemeId = readerSettings.appTheme,
                            isDark = pal.isDark,
                            onSelectTheme = { nextThemeId ->
                                onUpdateSettings(readerSettings.copy(appTheme = nextThemeId))
                            },
                        )
                        SettingsRowDivider()
                        val currentScript = ChineseScriptConverter.sanitizeMode(readerSettings.chineseConversionMode)
                        SettingsSegmentedPillsBlock(
                            title = "简繁转换",
                            options = listOf(
                                ChineseScriptConverter.MODE_OFF to "关闭",
                                ChineseScriptConverter.MODE_S2T to "简体转繁体",
                                ChineseScriptConverter.MODE_T2S to "繁体转简体",
                            ),
                            selectedKey = currentScript,
                            onSelect = { mode ->
                                onUpdateSettings(readerSettings.copy(chineseConversionMode = mode))
                            },
                        )
                    }

                    SettingsGroupHeader("排版与动效")
                    SettingsCard {
                        SettingsSegmentedPillsBlock(
                            title = "阅读器分栏",
                            options = listOf(
                                "auto" to "自动",
                                "single" to "单栏",
                                "double" to "双栏",
                            ),
                            selectedKey = when (readerSettings.dualColumnMode.lowercase()) {
                                "single" -> "single"
                                "double" -> "double"
                                else -> "auto"
                            },
                            onSelect = { nextMode ->
                                onUpdateSettings(readerSettings.copy(dualColumnMode = nextMode))
                            },
                        )
                        SettingsRowDivider()
                        SettingsSwitchRow(
                            icon = WeReadIconName.INDENT,
                            title = "正文首行缩进",
                            checked = readerSettings.firstLineIndent,
                            onCheckedChange = { onUpdateSettings(readerSettings.copy(firstLineIndent = it)) },
                        )
                        SettingsRowDivider()
                        val reduceMotionPref = LocalOmniReduceMotionPreference.current
                        val setReduceMotionPref = LocalOmniSetReduceMotionPreference.current
                        SettingsSwitchRow(
                            icon = WeReadIconName.SLIDERS,
                            title = "减弱动态效果",
                            checked = reduceMotionPref,
                            onCheckedChange = setReduceMotionPref,
                        )
                    }
                }
            }

            SettingsSplitCategory.FEATURE_MODULES -> {
                SplitDetailScrollColumn(
                    title = if (showHeader) "功能模块" else "",
                ) {
                    FeatureModulesSettingsCard(
                        readerSettings = readerSettings,
                        onUpdateSettings = onUpdateSettings,
                    )
                }
            }

            SettingsSplitCategory.SOURCES_CONTENT -> {
                val fm = readerSettings.featureModules
                SplitDetailScrollColumn(title = if (showHeader) "扩展书库" else "") {
                    if (fm.transferAndOpdsEnabled) {
                        SettingsCard {
                            SettingsNavRow(
                                icon = WeReadIconName.OPDS_CATALOG,
                                title = "OPDS 在线书库",
                                valueText = "",
                                onClick = onOpenOpdsCatalog,
                            )
                        }
                    }
                }
            }

            SettingsSplitCategory.SYNC_BACKUP_NOTES -> {
                val fm = readerSettings.featureModules
                Column(modifier = Modifier.fillMaxSize()) {
                    if (showHeader) {
                        SplitEmbeddedHeaderStrip(
                            title = if (fm.syncAndBackupEnabled) "同步与备份" else "笔记与传书",
                            actions = emptyList(),
                        )
                    }
                    if (fm.syncAndBackupEnabled) {
                        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                            renderWebDavBody {
                                SettingsCard {
                                    if (fm.transferAndOpdsEnabled) {
                                        SettingsNavRow(
                                            icon = WeReadIconName.WIFI_TRANSFER,
                                            title = "Wi-Fi 传书",
                                            valueText = "",
                                            onClick = onOpenLanTransfer,
                                        )
                                        SettingsRowDivider()
                                        SettingsNavRow(
                                            icon = WeReadIconName.OPDS_CATALOG,
                                            title = "OPDS 书库",
                                            valueText = "",
                                            onClick = onOpenOpdsCatalog,
                                        )
                                        SettingsRowDivider()
                                    }
                                    SettingsNavRow(
                                        icon = WeReadIconName.HIGHLIGHT_NOTE,
                                        title = "全部划线笔记",
                                        valueText = "${overview.notesCount} 条",
                                        onClick = onOpenAllNotes,
                                    )
                                    SettingsRowDivider()
                                    SettingsNavRow(
                                        icon = WeReadIconName.EXPORT_MD,
                                        title = "导出全部笔记",
                                        valueText = "Markdown",
                                        onClick = onExportAllNotes,
                                    )
                                }
                            }
                        }
                    } else {
                        SplitDetailScrollColumn(title = "笔记与数据") {
                            SettingsCard {
                                if (fm.transferAndOpdsEnabled) {
                                    SettingsNavRow(
                                        icon = WeReadIconName.WIFI_TRANSFER,
                                        title = "Wi-Fi 传书",
                                        valueText = "",
                                        onClick = onOpenLanTransfer,
                                    )
                                    SettingsRowDivider()
                                    SettingsNavRow(
                                        icon = WeReadIconName.OPDS_CATALOG,
                                        title = "OPDS 书库",
                                        valueText = "",
                                        onClick = onOpenOpdsCatalog,
                                    )
                                    SettingsRowDivider()
                                }
                                SettingsNavRow(
                                    icon = WeReadIconName.HIGHLIGHT_NOTE,
                                    title = "全部笔记",
                                    valueText = "${overview.notesCount} 条",
                                    onClick = onOpenAllNotes,
                                )
                                SettingsRowDivider()
                                SettingsNavRow(
                                    icon = WeReadIconName.EXPORT_MD,
                                    title = "导出全部笔记",
                                    valueText = "Markdown",
                                    onClick = onExportAllNotes,
                                )
                            }
                        }
                    }
                }
            }

            SettingsSplitCategory.STATS_STORAGE_ABOUT -> {
                val fm = readerSettings.featureModules
                SplitDetailScrollColumn(title = if (showHeader) "统计与关于" else "") {
                    SettingsOverviewSection(
                        overview = overview,
                        statsEnabled = fm.statsAndCustomStylingEnabled,
                        onOpenReadingStats = onOpenReadingStats,
                        onExportAllNotes = onOpenAllNotes,
                    )
                    SettingsGroupHeader("应用与存储")
                    SettingsCard {
                        SettingsNavRow(
                            icon = WeReadIconName.DELETE,
                            title = "清理缓存",
                            valueText = cacheSizeLabel,
                            onClick = onClearCache,
                        )
                    }
                    SettingsGroupHeader("关于境阅")
                    SettingsAboutBrandCard(versionLabel = appVersionLabel)
                }
            }

            SettingsSplitCategory.SUPPORT_AUTHOR -> {
                SplitDetailScrollColumn(title = if (showHeader) "支持作者" else "") {
                    SupportAuthorContent(
                        onOpenInBrowser = onOpenSupportAuthorBrowser,
                        onCopyLink = onCopySupportAuthorLink,
                        embeddedInScroll = true,
                    )
                }
            }
        }
    }
}

@Composable
private fun SplitDetailScrollColumn(
    title: String,
    subtitle: String = "",
    content: @Composable () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(
                    horizontal = OmniSpacingTokens.INSET_SPACIOUS,
                    vertical = OmniSpacingTokens.INSET_DEFAULT,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            if (title.isNotBlank() || subtitle.isNotBlank()) {
                Column(verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050)) {
                    if (title.isNotBlank()) {
                        Text(
                            text = title,
                            color = surfacePal.inkPrimary,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                    if (subtitle.isNotBlank()) {
                        Text(
                            text = subtitle,
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                    }
                }
            }
            content()
            Spacer(modifier = Modifier.height(OmniSpacingTokens.SPACE_200))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SplitEmbeddedHeaderStrip(
    title: String,
    actions: List<Pair<String, () -> Unit>>,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val pillShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(surfacePal.paperCanvas),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .fillMaxWidth()
                .padding(
                    start = OmniSpacingTokens.INSET_DEFAULT,
                    end = OmniSpacingTokens.INSET_DEFAULT,
                    top = OmniSpacingTokens.INSET_DEFAULT,
                    bottom = OmniSpacingTokens.STACK_TIGHT,
                ),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                color = surfacePal.inkPrimary,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (actions.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                ) {
                    actions.forEach { (label, onClick) ->
                        Box(
                            modifier = Modifier
                                .clip(pillShape)
                                .background(surfacePal.paperSurface)
                                .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.inkHairline, pillShape)
                                .clickable(role = Role.Button, onClick = onClick)
                                .padding(horizontal = 11.dp, vertical = 5.dp),
                        ) {
                            Text(
                                text = label,
                                color = surfacePal.inkSecondary,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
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
private fun GlobalAppThemePickerBlock(
    selectedThemeId: String,
    isDark: Boolean,
    onSelectTheme: (String) -> Unit,
) {
    val surfacePal = omniSurfacePalette(isDark)
    val cardShape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = OmniSpacingTokens.INSET_COMPACT,
            ),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
    ) {
            Text(
                text = "全局主题",
                color = surfacePal.inkPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
            )
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            OMNI_APP_THEMES.chunked(3).forEach { rowThemes ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    rowThemes.forEach { spec ->
                        val previewPal = if (isDark) spec.dark else spec.light
                        val active = spec.id == selectedThemeId
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clip(cardShape)
                                .background(previewPal.paperCanvas)
                                .border(
                                    width = if (active) 1.5.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = if (active) previewPal.accent else previewPal.inkHairline,
                                    shape = cardShape,
                                )
                                .clickable(role = Role.RadioButton) { onSelectTheme(spec.id) }
                                .padding(horizontal = 10.dp, vertical = 10.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(22.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(previewPal.paperSurface)
                                    .border(
                                        width = OmniShapeTokens.HAIRLINE_WIDTH,
                                        color = previewPal.inkHairline,
                                        shape = RoundedCornerShape(6.dp),
                                    )
                                    .padding(horizontal = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .height(8.dp)
                                        .fillMaxWidth(0.45f)
                                        .clip(RoundedCornerShape(4.dp))
                                        .background(previewPal.inkPrimary.copy(alpha = 0.22f)),
                                )
                                Box(
                                    modifier = Modifier
                                        .height(10.dp)
                                        .widthIn(min = 10.dp)
                                        .clip(RoundedCornerShape(5.dp))
                                        .background(previewPal.accent),
                                )
                            }
                            Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                                Text(
                                    text = spec.label,
                                    color = if (active) previewPal.accent else previewPal.inkPrimary,
                                    fontSize = 13.sp,
                                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = spec.tagline,
                                    color = previewPal.inkSecondary,
                                    fontSize = 10.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
