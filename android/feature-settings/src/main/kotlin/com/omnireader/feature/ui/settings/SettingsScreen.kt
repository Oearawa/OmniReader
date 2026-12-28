package com.omnireader.feature.ui.settings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.ReaderSettings
import com.omnireader.feature.settings.R
import com.omnireader.feature.ui.stats.formatReadingDuration
import com.omnireader.feature.ui.theme.LocalOmniReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalOmniSetReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlassBottomSheet
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadHandleColor
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import kotlin.math.roundToInt

enum class SettingsSubPage {
    NONE,
    READING_INTERACTION,
    APPEARANCE_LAYOUT,
    FEATURE_MODULES,
    TRANSFER_LIBRARY,
    WEBDAV_SYNC,
    NOTES_MANAGER,
    STATS_STORAGE_ABOUT,
    SUPPORT_AUTHOR,
}

@Immutable
data class SettingsPaneLayoutSpec(
    val isSplitPane: Boolean,
    val leftCols: Int,
    val rightCols: Int,
    val leftPaneWidthDp: Int,
    val rightPaneWidthDp: Int,
)

fun resolveSettingsPaneLayout(widthDp: Float): SettingsPaneLayoutSpec {
    val safeW = if (!widthDp.isFinite() || widthDp <= 0f) 0f else widthDp
    if (safeW < 640f) {
        return SettingsPaneLayoutSpec(
            isSplitPane = false,
            leftCols = 24,
            rightCols = 0,
            leftPaneWidthDp = 0,
            rightPaneWidthDp = 0,
        )
    }
    val leftW = if (safeW < 840f) {
        (safeW * 8f / 24f).roundToInt().coerceIn(220, 248)
    } else {
        (safeW * 7f / 24f).roundToInt().coerceIn(260, 300)
    }
    val rightW = (safeW.roundToInt() - leftW).coerceAtLeast(0)
    return SettingsPaneLayoutSpec(
        isSplitPane = true,
        leftCols = 8,
        rightCols = 16,
        leftPaneWidthDp = leftW,
        rightPaneWidthDp = rightW,
    )
}

@Composable
fun SettingsSubPageScaffold(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(surfacePal.paperCanvas)
                .heightIn(min = 52.dp)
                .padding(horizontal = OmniSpacingTokens.SPACE_100),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = onBack) {
                WeReadLineIcon(
                    name = WeReadIconName.BACK,
                    contentDescription = "返回设置",
                    tint = surfacePal.inkPrimary,
                    size = 20.dp,
                )
            }
            Text(
                text = title,
                color = surfacePal.inkPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
            )
        }
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            content()
        }
    }
}

@Composable
fun SettingsSplitDetailScaffold(
    title: String,
    onShowOverview: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(surfacePal.paperCanvas)
                .heightIn(min = 52.dp)
                .padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                color = surfacePal.inkPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            WeReadTonalPillButton(
                text = "概览",
                palette = pal,
                onClick = onShowOverview,
            )
        }
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            content()
        }
    }
}

@Composable
fun SettingsOverviewDetailPane(
    overview: SettingsOverviewStats,
    readerSettings: ReaderSettings,
    replaceRuleCount: Int,
    webDavConfigured: Boolean,
    cacheSizeLabel: String,
    appVersionLabel: String,
    onOpenReadingStats: () -> Unit,
    onOpenAllNotes: () -> Unit,
    onOpenWebDavSync: () -> Unit,
    onOpenReplaceRules: () -> Unit,
    onOpenLanTransfer: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 680.dp)
                .verticalScroll(rememberScrollState())
                .padding(
                    horizontal = OmniSpacingTokens.SPACE_300,
                    vertical = OmniSpacingTokens.SPACE_250,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            Text(
                text = "阅读与同步概览",
                color = surfacePal.inkPrimary,
                fontSize = 22.sp,
                fontWeight = FontWeight.Bold,
            )

            // Hero metrics card
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_SPACIOUS),
                modifier = Modifier.omniPressable { onOpenReadingStats() },
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050)) {
                        Text(
                            text = "累计阅读时长",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                        Text(
                            text = formatReadingDuration(overview.totalDurationSec),
                            color = surfacePal.inkPrimary,
                            fontSize = 28.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            text = "本月已读 ${formatReadingDuration(overview.monthDurationSec)}",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_025),
                    ) {
                        Text("统计详情", color = surfacePal.accent, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                        WeReadLineIcon(
                            name = WeReadIconName.CHEVRON_RIGHT,
                            tint = surfacePal.accent,
                            size = 16.dp,
                        )
                    }
                }
                Spacer(modifier = Modifier.height(OmniSpacingTokens.SPACE_200))
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                )
                Spacer(modifier = Modifier.height(OmniSpacingTokens.SPACE_150))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                ) {
                    OverviewMetricTile(
                        label = "在读",
                        value = "${overview.readingBooksCount} 本",
                        modifier = Modifier.weight(1f),
                        onClick = onOpenReadingStats,
                    )
                    OverviewMetricTile(
                        label = "读完",
                        value = "${overview.finishedBooksCount} 本",
                        modifier = Modifier.weight(1f),
                        onClick = onOpenReadingStats,
                    )
                    OverviewMetricTile(
                        label = "笔记",
                        value = "${overview.notesCount} 条",
                        modifier = Modifier.weight(1f),
                        onClick = onOpenAllNotes,
                    )
                }
            }

            // Current preferences summary card
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(0.dp),
            ) {
                Text(
                    text = "当前阅读配置",
                    color = surfacePal.inkPrimary,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(
                        horizontal = OmniSpacingTokens.INSET_DEFAULT,
                        vertical = OmniSpacingTokens.INSET_COMPACT,
                    ),
                )
                SettingsRowDivider()
                OverviewKeyValueRow("外观模式", darkModeDisplayLabel(readerSettings.darkMode))
                SettingsRowDivider()
                OverviewKeyValueRow("翻页方式", pageTurnModeDisplayLabel(readerSettings.pageTurnMode))
                SettingsRowDivider()
                OverviewKeyValueRow(
                    "预加载章节",
                    if (readerSettings.preloadChapterCount <= 0) "关闭" else "后 ${readerSettings.preloadChapterCount} 章",
                )
                SettingsRowDivider()
                OverviewKeyValueRow(
                    "云同步状态",
                    if (webDavConfigured) "WebDAV 已配置" else "WebDAV 未配置",
                )
                SettingsRowDivider()
                OverviewKeyValueRow("替换净化 / 缓存", "$replaceRuleCount 条规则 · $cacheSizeLabel")
            }

            Text(
                text = "境阅 · OmniReader $appVersionLabel",
                color = surfacePal.inkMuted,
                fontSize = 12.sp,
                modifier = Modifier.padding(top = OmniSpacingTokens.SPACE_050),
            )
        }
    }
}

@Composable
private fun OverviewMetricTile(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
            .background(surfacePal.paperCanvas)
            .omniPressable { onClick() }
            .padding(
                horizontal = OmniSpacingTokens.INSET_COMPACT,
                vertical = OmniSpacingTokens.SPACE_100,
            ),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_025),
    ) {
        Text(text = label, color = surfacePal.inkSecondary, fontSize = 12.sp)
        Text(
            text = value,
            color = surfacePal.inkPrimary,
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun OverviewKeyValueRow(
    label: String,
    value: String,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = OmniSpacingTokens.INSET_COMPACT,
            ),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text = label, color = surfacePal.inkSecondary, fontSize = 13.sp)
        Text(
            text = value,
            color = surfacePal.inkPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

data class SettingsOverviewStats(
    val totalDurationSec: Int = 0,
    val monthDurationSec: Int = 0,
    val readingBooksCount: Int = 0,
    val finishedBooksCount: Int = 0,
    val notesCount: Int = 0,
    val enabledSourcesCount: Int = 0,
    val totalSourcesCount: Int = 0,
)

fun pageTurnModeDisplayLabel(mode: String): String = when (mode) {
    "simulation" -> "仿真翻页"
    "scroll" -> "上下滚动"
    "none" -> "无动画"
    else -> "平移翻页"
}

fun darkModeDisplayLabel(mode: String): String = when (mode) {
    "light" -> "浅色"
    "dark" -> "深色"
    else -> "跟随系统"
}

@Composable
fun SettingsScreen(
    overview: SettingsOverviewStats,
    readerSettings: ReaderSettings,
    webDavConfigured: Boolean,
    cacheSizeLabel: String,
    appVersionLabel: String,
    onSelectCategory: (SettingsSplitCategory) -> Unit,
    onOpenReadingStats: () -> Unit,
    onOpenAllNotes: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val fm = readerSettings.featureModules

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
        contentAlignment = Alignment.TopCenter,
    ) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 720.dp),
            contentPadding = PaddingValues(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = OmniSpacingTokens.INSET_COMPACT,
            ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_150),
        ) {
            item {
                Text(
                    text = "设置",
                    color = surfacePal.inkPrimary,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(vertical = OmniSpacingTokens.SPACE_050),
                )
            }

            item {
                SettingsGroupHeader("阅读与偏好")
                SettingsCard {
                    SettingsNavRow(
                        icon = WeReadIconName.BOOK_OPEN,
                        title = "阅读与交互",
                        valueText = "",
                        onClick = { onSelectCategory(SettingsSplitCategory.READING_INTERACTION) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.MOON,
                        title = "外观与排版",
                        valueText = "",
                        onClick = { onSelectCategory(SettingsSplitCategory.APPEARANCE_LAYOUT) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.SLIDERS,
                        title = "功能模块",
                        valueText = "",
                        onClick = { onSelectCategory(SettingsSplitCategory.FEATURE_MODULES) },
                    )
                }
            }

            item {
                SettingsGroupHeader("内容与数据")
                SettingsCard {
                    SettingsNavRow(
                        icon = WeReadIconName.WIFI_TRANSFER,
                        title = "传书与书库",
                        valueText = if (fm.transferAndOpdsEnabled) "Wi-Fi 传书" else "本地导入",
                        onClick = { onSelectCategory(SettingsSplitCategory.TRANSFER_LIBRARY) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.SYNC,
                        title = "同步与备份",
                        valueText = if (!fm.syncAndBackupEnabled) "已关闭" else if (webDavConfigured) "已配置" else "",
                        onClick = { onSelectCategory(SettingsSplitCategory.SYNC_BACKUP_NOTES) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.HIGHLIGHT_NOTE,
                        title = "笔记",
                        valueText = if (overview.notesCount > 0) "${overview.notesCount} 条" else "",
                        onClick = { onSelectCategory(SettingsSplitCategory.NOTES_MANAGER) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.INFO,
                        title = "存储与关于",
                        valueText = "",
                        onClick = { onSelectCategory(SettingsSplitCategory.STATS_STORAGE_ABOUT) },
                    )
                    SettingsRowDivider()
                    SettingsNavRow(
                        icon = WeReadIconName.HEART,
                        title = "支持作者",
                        valueText = "",
                        onClick = { onSelectCategory(SettingsSplitCategory.SUPPORT_AUTHOR) },
                    )
                }
            }

            item { Spacer(modifier = Modifier.height(16.dp)) }
        }
    }
}

@Composable
internal fun FeatureModulesSettingsCard(
    readerSettings: ReaderSettings,
    onUpdateSettings: (ReaderSettings) -> Unit,
) {
    val fm = readerSettings.featureModules
    SettingsCard {
        SettingsSwitchRow(
            icon = WeReadIconName.HEADPHONES,
            title = "语音听书",
            checked = fm.ttsEnabled,
            onCheckedChange = { enabled ->
                onUpdateSettings(
                    readerSettings.copy(featureModules = fm.copy(ttsEnabled = enabled)),
                )
            },
        )
        SettingsRowDivider()
        SettingsSwitchRow(
            icon = WeReadIconName.SYNC,
            title = "云同步与备份",
            checked = fm.syncAndBackupEnabled,
            onCheckedChange = { enabled ->
                onUpdateSettings(
                    readerSettings.copy(featureModules = fm.copy(syncAndBackupEnabled = enabled)),
                )
            },
        )
        SettingsRowDivider()
        SettingsSwitchRow(
            icon = WeReadIconName.WIFI_TRANSFER,
            title = "Wi-Fi 局域网传书",
            checked = fm.transferAndOpdsEnabled,
            onCheckedChange = { enabled ->
                onUpdateSettings(
                    readerSettings.copy(featureModules = fm.copy(transferAndOpdsEnabled = enabled)),
                )
            },
        )
        SettingsRowDivider()
        SettingsSwitchRow(
            icon = WeReadIconName.SLIDERS,
            title = "阅读统计与自定义样式",
            checked = fm.statsAndCustomStylingEnabled,
            onCheckedChange = { enabled ->
                onUpdateSettings(
                    readerSettings.copy(featureModules = fm.copy(statsAndCustomStylingEnabled = enabled)),
                )
            },
        )
    }
}

@Composable
internal fun SettingsOverviewSection(
    overview: SettingsOverviewStats,
    statsEnabled: Boolean = true,
    onOpenReadingStats: () -> Unit,
    onExportAllNotes: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Column(verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT)) {
        // Total reading duration hero card
        if (statsEnabled) {
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(
                    horizontal = 18.dp,
                    vertical = OmniSpacingTokens.INSET_DEFAULT,
                ),
                modifier = Modifier.omniPressable { onOpenReadingStats() },
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050)) {
                        Text(
                            text = "累计阅读时长",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                        Text(
                            text = formatReadingDuration(overview.totalDurationSec),
                            color = surfacePal.inkPrimary,
                            fontSize = 24.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            text = "本月已读 ${formatReadingDuration(overview.monthDurationSec)}",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_025),
                    ) {
                        Text("统计详情", color = surfacePal.accent, fontSize = 13.sp)
                        WeReadLineIcon(
                            name = WeReadIconName.CHEVRON_RIGHT,
                            tint = surfacePal.accent,
                            size = 16.dp,
                        )
                    }
                }
            }
        }

        // 2-column compact stat grid
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
        ) {
            SettingsMiniStatCard(
                label = "在读",
                value = "${overview.readingBooksCount} 本",
                modifier = Modifier.weight(1f),
                onClick = if (statsEnabled) onOpenReadingStats else ({}),
            )
            SettingsMiniStatCard(
                label = "读完",
                value = "${overview.finishedBooksCount} 本",
                modifier = Modifier.weight(1f),
                onClick = if (statsEnabled) onOpenReadingStats else ({}),
            )
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
        ) {
            SettingsMiniStatCard(
                label = "笔记",
                value = "${overview.notesCount} 条",
                modifier = Modifier.weight(1f),
                onClick = onExportAllNotes,
            )
        }
    }
}

@Composable
private fun SettingsMiniStatCard(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(
            horizontal = OmniSpacingTokens.INSET_DEFAULT,
            vertical = 14.dp,
        ),
        modifier = modifier.omniPressable { onClick() },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(text = label, color = surfacePal.inkSecondary, fontSize = 13.sp)
            Text(
                text = value,
                color = surfacePal.inkPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
            )
        }
    }
}

@Composable
internal fun SettingsAboutBrandCard(versionLabel: String) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val logoRes = if (pal.isDark) R.drawable.ic_brand_mark_dark else R.drawable.ic_brand_mark_light
    val badgeBg = if (pal.isDark) surfacePal.paperElevated else surfacePal.paperCanvas
    val displayVersion = if (versionLabel.startsWith("OmniReader ")) {
        versionLabel.removePrefix("OmniReader ").trim()
    } else {
        versionLabel
    }
    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Surface(
                color = badgeBg,
                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                border = BorderStroke(OmniShapeTokens.BORDER_WIDTH, surfacePal.inkHairline),
                modifier = Modifier.size(54.dp),
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.fillMaxSize().padding(7.dp),
                ) {
                    Image(
                        painter = painterResource(id = logoRes),
                        contentDescription = "境阅 · OmniReader",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    Text(
                        text = "境阅 · OmniReader",
                        color = surfacePal.inkPrimary,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Surface(
                        color = weReadAccentSoftBg(pal),
                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                    ) {
                        Text(
                            text = displayVersion,
                            color = surfacePal.accent,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun SettingsGroupHeader(title: String) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Text(
        text = title,
        color = surfacePal.inkSecondary,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        modifier = Modifier.padding(start = 6.dp, bottom = 6.dp),
    )
}

@Composable
internal fun SettingsCard(content: @Composable ColumnScope.() -> Unit) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(0.dp),
        content = content,
    )
}

@Composable
internal fun SettingsRowDivider() {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    HorizontalDivider(
        thickness = OmniShapeTokens.HAIRLINE_WIDTH,
        color = surfacePal.inkHairline,
        modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
    )
}

@Composable
internal fun SettingsNavRow(
    icon: WeReadIconName,
    title: String,
    valueText: String,
    showArrow: Boolean = true,
    selected: Boolean = false,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val rowBg = if (selected) weReadAccentSoftBg(pal) else Color.Transparent
    val iconTint = if (selected) surfacePal.accent else surfacePal.inkSecondary
    val titleColor = if (selected) surfacePal.accent else surfacePal.inkPrimary
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 54.dp)
            .background(rowBg)
            .omniPressable(enabled = showArrow) { onClick() }
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = OmniSpacingTokens.INSET_COMPACT,
            ),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier.weight(1f, fill = false),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
        ) {
            WeReadLineIcon(
                name = icon,
                tint = iconTint,
                size = 18.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
            Text(
                text = title,
                color = titleColor,
                fontSize = 15.sp,
                fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
        ) {
            if (valueText.isNotEmpty()) {
                Text(
                    text = valueText,
                    color = if (selected) surfacePal.accent else surfacePal.inkSecondary,
                    fontSize = 13.sp,
                    maxLines = 1,
                )
            }
            if (showArrow) {
                WeReadLineIcon(
                    name = WeReadIconName.CHEVRON_RIGHT,
                    tint = iconTint,
                    size = 16.dp,
                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                )
            }
        }
    }
}

@Composable
internal fun SettingsSwitchRow(
    icon: WeReadIconName,
    title: String,
    subtitle: String? = null,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 54.dp)
            .clickable { onCheckedChange(!checked) }
            .padding(horizontal = 16.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .padding(end = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            WeReadLineIcon(
                name = icon,
                tint = pal.secondaryText,
                size = 18.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = title,
                    color = pal.primaryText,
                    fontSize = 15.sp,
                )
                if (!subtitle.isNullOrBlank()) {
                    Text(
                        text = subtitle,
                        color = pal.secondaryText,
                        fontSize = 12.sp,
                        lineHeight = 16.sp,
                    )
                }
            }
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = pal.accent,
                uncheckedThumbColor = Color.White,
                uncheckedTrackColor = pal.controlBg,
                uncheckedBorderColor = weReadSubtleBorder(pal),
            ),
        )
    }
}
