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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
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
import com.omnireader.feature.ui.theme.OmniMetricCell
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.SettingsSubPageTransitionMode
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg

enum class SettingsSplitCategory {
    READING_INTERACTION,
    APPEARANCE_LAYOUT,
    FEATURE_MODULES,
    SOURCES_CONTENT,
    TRANSFER_LIBRARY,
    SYNC_BACKUP_NOTES,
    NOTES_MANAGER,
    STATS_STORAGE_ABOUT,
    SUPPORT_AUTHOR,
}

fun SettingsSplitCategory.toSettingsSubPage(): SettingsSubPage = when (this) {
    SettingsSplitCategory.READING_INTERACTION -> SettingsSubPage.READING_INTERACTION
    SettingsSplitCategory.APPEARANCE_LAYOUT -> SettingsSubPage.APPEARANCE_LAYOUT
    SettingsSplitCategory.FEATURE_MODULES -> SettingsSubPage.FEATURE_MODULES
    SettingsSplitCategory.SOURCES_CONTENT -> SettingsSubPage.NONE
    SettingsSplitCategory.TRANSFER_LIBRARY -> SettingsSubPage.TRANSFER_LIBRARY
    SettingsSplitCategory.SYNC_BACKUP_NOTES -> SettingsSubPage.WEBDAV_SYNC
    SettingsSplitCategory.NOTES_MANAGER -> SettingsSubPage.NOTES_MANAGER
    SettingsSplitCategory.STATS_STORAGE_ABOUT -> SettingsSubPage.STATS_STORAGE_ABOUT
    SettingsSplitCategory.SUPPORT_AUTHOR -> SettingsSubPage.SUPPORT_AUTHOR
}

fun SettingsSubPage.toSplitCategoryOrNull(): SettingsSplitCategory? = when (this) {
    SettingsSubPage.NONE -> null
    SettingsSubPage.READING_INTERACTION -> SettingsSplitCategory.READING_INTERACTION
    SettingsSubPage.APPEARANCE_LAYOUT -> SettingsSplitCategory.APPEARANCE_LAYOUT
    SettingsSubPage.FEATURE_MODULES -> SettingsSplitCategory.FEATURE_MODULES
    SettingsSubPage.TRANSFER_LIBRARY -> SettingsSplitCategory.TRANSFER_LIBRARY
    SettingsSubPage.WEBDAV_SYNC -> SettingsSplitCategory.SYNC_BACKUP_NOTES
    SettingsSubPage.NOTES_MANAGER -> SettingsSplitCategory.NOTES_MANAGER
    SettingsSubPage.STATS_STORAGE_ABOUT -> SettingsSplitCategory.STATS_STORAGE_ABOUT
    SettingsSubPage.SUPPORT_AUTHOR -> SettingsSplitCategory.SUPPORT_AUTHOR
}

fun SettingsSplitCategory.displayTitle(syncAndBackupEnabled: Boolean = true): String = when (this) {
    SettingsSplitCategory.READING_INTERACTION -> "阅读与交互"
    SettingsSplitCategory.APPEARANCE_LAYOUT -> "外观与排版"
    SettingsSplitCategory.FEATURE_MODULES -> "功能模块"
    SettingsSplitCategory.SOURCES_CONTENT -> "扩展书库"
    SettingsSplitCategory.TRANSFER_LIBRARY -> "传书与书库"
    SettingsSplitCategory.SYNC_BACKUP_NOTES -> "同步与备份"
    SettingsSplitCategory.NOTES_MANAGER -> "笔记"
    SettingsSplitCategory.STATS_STORAGE_ABOUT -> "存储与关于"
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
            icon = WeReadIconName.WIFI_TRANSFER,
            title = "传书与书库",
            selected = activeCategory == SettingsSplitCategory.TRANSFER_LIBRARY,
            onClick = { onSelectCategory(SettingsSplitCategory.TRANSFER_LIBRARY) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.SYNC,
            title = "同步与备份",
            selected = activeCategory == SettingsSplitCategory.SYNC_BACKUP_NOTES,
            onClick = { onSelectCategory(SettingsSplitCategory.SYNC_BACKUP_NOTES) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.HIGHLIGHT_NOTE,
            title = "笔记",
            selected = activeCategory == SettingsSplitCategory.NOTES_MANAGER,
            onClick = { onSelectCategory(SettingsSplitCategory.NOTES_MANAGER) },
        )
        SettingsCategoryNavItem(
            icon = WeReadIconName.INFO,
            title = "存储与关于",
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
    onOpenTtsSettings: () -> Unit = {},
    onOpenReplaceRules: () -> Unit,
    onOpenLanTransfer: () -> Unit,
    onImportLocalBooks: () -> Unit = {},
    onOpenSyncBackup: () -> Unit = {},
    onOpenAllNotes: () -> Unit,
    onExportAllNotes: () -> Unit,
    onClearCache: () -> Unit,
    onOpenSupportAuthorBrowser: () -> Unit = {},
    onCopySupportAuthorLink: () -> Unit = {},
    renderWebDavBody: @Composable ((@Composable () -> Unit)?) -> Unit,
    renderNotesBody: @Composable () -> Unit = {},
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

                    SettingsGroupHeader("听书朗读")
                    SettingsCard {
                        val ttsEnabled = readerSettings.featureModules.ttsEnabled
                        SettingsSwitchRow(
                            icon = WeReadIconName.HEADPHONES,
                            title = "启用语音听书",
                            subtitle = "在阅读页工具栏显示听书入口并支持后台朗读",
                            checked = ttsEnabled,
                            onCheckedChange = { enabled ->
                                onUpdateSettings(
                                    readerSettings.copy(
                                        featureModules = readerSettings.featureModules.copy(ttsEnabled = enabled),
                                    ),
                                )
                            },
                        )
                        if (ttsEnabled) {
                            SettingsRowDivider()
                            val speedOptions = listOf(
                                "0.75" to "0.75x",
                                "1.0" to "1.0x",
                                "1.25" to "1.25x",
                                "1.5" to "1.5x",
                                "2.0" to "2.0x",
                            )
                            val closestSpeedKey = speedOptions.minByOrNull { (k, _) ->
                                kotlin.math.abs((k.toDoubleOrNull() ?: 1.0) - readerSettings.ttsSpeechRate)
                            }?.first ?: "1.0"
                            SettingsSegmentedPillsBlock(
                                title = "默认朗读语速",
                                options = speedOptions,
                                selectedKey = closestSpeedKey,
                                onSelect = { key ->
                                    val rate = key.toDoubleOrNull() ?: 1.0
                                    onUpdateSettings(readerSettings.copy(ttsSpeechRate = rate))
                                },
                            )
                            SettingsRowDivider()
                            SettingsNavRow(
                                icon = WeReadIconName.SLIDERS,
                                title = "音色、后台播放与跳过规则",
                                valueText = "管理",
                                onClick = onOpenTtsSettings,
                            )
                        }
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
                SplitDetailScrollColumn(title = if (showHeader) "扩展书库" else "") {}
            }

            SettingsSplitCategory.TRANSFER_LIBRARY -> {
                val fm = readerSettings.featureModules
                SplitDetailScrollColumn(title = if (showHeader) "传书与书库" else "") {
                    TransferLibraryHeroCard(
                        readingBooksCount = overview.readingBooksCount,
                        finishedBooksCount = overview.finishedBooksCount,
                        transferModuleEnabled = fm.transferAndOpdsEnabled,
                    )

                    SettingsGroupHeader("导入与传书")
                    SettingsCard {
                        TransferLibraryActionRow(
                            icon = WeReadIconName.PLUS,
                            title = "本地文件导入",
                            subtitle = "从设备存储选择 TXT、EPUB、PDF、MOBI 等书籍",
                            badgeText = "支持 6 种格式",
                            enabled = true,
                            onClick = onImportLocalBooks,
                        )
                        SettingsRowDivider()
                        TransferLibraryActionRow(
                            icon = WeReadIconName.WIFI_TRANSFER,
                            title = "Wi-Fi 局域网传书",
                            subtitle = "同一局域网内通过电脑或手机浏览器极速传书",
                            badgeText = if (fm.transferAndOpdsEnabled) "" else "未开启",
                            enabled = fm.transferAndOpdsEnabled,
                            onClick = onOpenLanTransfer,
                        )
                    }

                    if (!fm.transferAndOpdsEnabled) {
                        OmniGroupedCard(
                            surfacePalette = surfacePal,
                            contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp),
                                ) {
                                    Text(
                                        text = "Wi-Fi 传书模块已关闭",
                                        color = surfacePal.inkPrimary,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                    Text(
                                        text = "开启后即可在同一局域网内通过浏览器极速传书",
                                        color = surfacePal.inkSecondary,
                                        fontSize = 12.sp,
                                    )
                                }
                                WeReadTonalPillButton(
                                    text = "立即开启",
                                    palette = pal,
                                    onClick = {
                                        onUpdateSettings(
                                            readerSettings.copy(
                                                featureModules = fm.copy(transferAndOpdsEnabled = true),
                                            ),
                                        )
                                    },
                                )
                            }
                        }
                    }

                    SettingsGroupHeader("书库整理与迁移")
                    SettingsCard {
                        TransferLibraryActionRow(
                            icon = WeReadIconName.FILTER_PURIFY,
                            title = "正文替换净化",
                            subtitle = "管理错字修正、水印清理与自定义正则过滤规则",
                            badgeText = if (replaceRuleCount > 0) "${replaceRuleCount} 条" else "",
                            enabled = true,
                            onClick = onOpenReplaceRules,
                        )
                        SettingsRowDivider()
                        TransferLibraryActionRow(
                            icon = WeReadIconName.BACKUP,
                            title = "同步与全量备份",
                            subtitle = "前往配置 WebDAV 云同步或导出书库本地备份包",
                            badgeText = if (fm.syncAndBackupEnabled) "" else "已关闭",
                            enabled = true,
                            onClick = onOpenSyncBackup,
                        )
                    }

                    SettingsGroupHeader("使用说明")
                    TransferLibraryGuideCard()
                }
            }

            SettingsSplitCategory.SYNC_BACKUP_NOTES -> {
                val fm = readerSettings.featureModules
                Column(modifier = Modifier.fillMaxSize()) {
                    if (showHeader) {
                        SplitEmbeddedHeaderStrip(
                            title = "同步与备份",
                            actions = emptyList(),
                        )
                    }
                    if (fm.syncAndBackupEnabled) {
                        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                            renderWebDavBody(null)
                        }
                    } else {
                        SplitDetailScrollColumn(title = "") {
                            OmniGroupedCard(
                                surfacePalette = surfacePal,
                                contentPadding = PaddingValues(OmniSpacingTokens.INSET_SPACIOUS),
                            ) {
                                Column(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_DEFAULT),
                                    horizontalAlignment = Alignment.Start,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(44.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(weReadAccentSoftBg(pal)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        WeReadLineIcon(
                                            name = WeReadIconName.SYNC,
                                            tint = surfacePal.accent,
                                            size = 22.dp,
                                        )
                                    }
                                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Text(
                                            text = "云同步与备份模块已关闭",
                                            color = surfacePal.inkPrimary,
                                            fontSize = 16.sp,
                                            fontWeight = FontWeight.SemiBold,
                                        )
                                        Text(
                                            text = "开启后可通过 WebDAV 跨设备同步阅读进度、书签、笔记与排版设置，并支持导出或恢复本地备份包。",
                                            color = surfacePal.inkSecondary,
                                            fontSize = 13.sp,
                                            lineHeight = 19.sp,
                                        )
                                    }
                                    WeReadPrimaryPillButton(
                                        text = "开启云同步与备份",
                                        palette = pal,
                                        onClick = {
                                            onUpdateSettings(
                                                readerSettings.copy(
                                                    featureModules = fm.copy(syncAndBackupEnabled = true),
                                                ),
                                            )
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
            }

            SettingsSplitCategory.NOTES_MANAGER -> {
                Box(modifier = Modifier.fillMaxSize()) {
                    renderNotesBody()
                }
            }

            SettingsSplitCategory.STATS_STORAGE_ABOUT -> {
                SplitDetailScrollColumn(title = if (showHeader) "存储与关于" else "") {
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TransferLibraryHeroCard(
    readingBooksCount: Int,
    finishedBooksCount: Int,
    transferModuleEnabled: Boolean,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val chipShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)
    val formats = listOf("TXT", "EPUB", "MOBI", "AZW3", "FB2", "PDF")

    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_SPACIOUS),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_DEFAULT)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(weReadAccentSoftBg(pal)),
                    contentAlignment = Alignment.Center,
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.BOOKSHELF,
                        tint = surfacePal.accent,
                        size = 22.dp,
                    )
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = "本地与无线书库",
                        color = surfacePal.inkPrimary,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "统一管理本地书籍导入与局域网 Wi-Fi 传书",
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
            ) {
                OmniMetricCell(
                    label = "在读书籍",
                    value = "${readingBooksCount} 本",
                    surfacePalette = surfacePal,
                    modifier = Modifier.weight(1f),
                )
                OmniMetricCell(
                    label = "已读完",
                    value = "${finishedBooksCount} 本",
                    surfacePalette = surfacePal,
                    modifier = Modifier.weight(1f),
                )
                OmniMetricCell(
                    label = "传书模块",
                    value = if (transferModuleEnabled) "已开启" else "已关闭",
                    surfacePalette = surfacePal,
                    highlight = transferModuleEnabled,
                    modifier = Modifier.weight(1f),
                )
            }

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                formats.forEach { fmt ->
                    Box(
                        modifier = Modifier
                            .clip(chipShape)
                            .background(surfacePal.paperCanvas)
                            .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.inkHairline, chipShape)
                            .padding(horizontal = 9.dp, vertical = 3.dp),
                    ) {
                        Text(
                            text = fmt,
                            color = surfacePal.inkSecondary,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }
        }
    }
}


@Composable
private fun TransferLibraryActionRow(
    icon: WeReadIconName,
    title: String,
    subtitle: String,
    badgeText: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = 13.dp,
            ),
        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(if (enabled) weReadAccentSoftBg(pal) else surfacePal.paperCanvas),
            contentAlignment = Alignment.Center,
        ) {
            WeReadLineIcon(
                name = icon,
                tint = if (enabled) surfacePal.accent else surfacePal.inkMuted,
                size = 18.dp,
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                color = if (enabled) surfacePal.inkPrimary else surfacePal.inkMuted,
                fontSize = 15.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = surfacePal.inkSecondary,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (badgeText.isNotBlank()) {
            Text(
                text = badgeText,
                color = surfacePal.inkSecondary,
                fontSize = 12.sp,
                maxLines = 1,
            )
        }
        WeReadLineIcon(
            name = WeReadIconName.CHEVRON_RIGHT,
            tint = if (enabled) surfacePal.inkSecondary else surfacePal.inkMuted,
            size = 16.dp,
        )
    }
}

@Composable
private fun TransferLibraryGuideCard() {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val tips = listOf(
        "局域网 Wi-Fi 传书需保证手机与电脑处于同一网络，支持在浏览器中批量拖拽上传。",
        "同一本书通过本地导入或 Wi-Fi 传书添加时，系统会按内容指纹自动匹配云端进度与笔记。",
    )
    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            tips.forEach { tip ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    Text(
                        text = "•",
                        color = surfacePal.accent,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = tip,
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                        modifier = Modifier.weight(1f),
                    )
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
