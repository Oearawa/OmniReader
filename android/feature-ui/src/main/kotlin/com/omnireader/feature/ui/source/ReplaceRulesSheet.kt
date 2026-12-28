package com.omnireader.feature.ui.source

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.ReplaceRuleContext
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRuleTarget
import com.omnireader.feature.ui.theme.LocalWeReadPalette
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
import com.omnireader.feature.ui.theme.weReadAccentSoftBg

/**
 * WeRead-minimal full-screen modal drawer for Replace/Purify rules,
 * featuring group filtering, JSON import/export, preset templates, per-book toggle,
 * and an inline live regex test sandbox with `[[OMNI_IMG:...]]` anchor protection preview.
 */
@Composable
fun ReplaceRulesSheet(
    rules: List<ReplaceRuleRecord>,
    currentBookId: String? = null,
    currentBookTitle: String = "",
    bookReplaceEnabled: Boolean = true,
    onToggleBookReplaceEnabled: ((Boolean) -> Unit)? = null,
    onUpsertRule: (ReplaceRuleRecord) -> Unit,
    onToggleRuleEnabled: (String, Boolean) -> Unit,
    onDeleteRule: (String) -> Unit,
    onImportRules: (List<ReplaceRuleRecord>) -> Unit,
    onExportJson: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    var selectedGroup by remember { mutableStateOf("") }
    var editingRule by remember { mutableStateOf<ReplaceRuleRecord?>(null) }
    var showImportPanel by remember { mutableStateOf(false) }
    var importRawJson by remember { mutableStateOf("") }
    var statusNotice by remember { mutableStateOf<String?>(null) }

    BackHandler {
        if (editingRule != null) {
            editingRule = null
        } else {
            onDismiss()
        }
    }

    val activeRules = remember(rules) { rules.filter { !it.deleted } }
    val groups = remember(activeRules) {
        activeRules.map { it.groupName.trim() }.filter { it.isNotEmpty() }.distinct()
    }
    val visibleRules = remember(activeRules, selectedGroup) {
        if (selectedGroup.isEmpty()) activeRules
        else activeRules.filter { it.groupName.trim() == selectedGroup }
    }

    Surface(
        modifier = Modifier.fillMaxSize(),
        color = surfacePal.paperCanvas,
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .imePadding(),
        ) {
            // Top bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(surfacePal.paperSurface)
                    .padding(horizontal = OmniSpacingTokens.INSET_COMPACT, vertical = 10.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.FILTER_PURIFY,
                        tint = surfacePal.accent,
                        size = 20.dp,
                    )
                    Column {
                        Text(
                            text = "替换净化规则",
                            color = surfacePal.inkPrimary,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            text = "已启用 ${activeRules.count { it.enabled }} / ${activeRules.size} 条 · 自动保护插图标记",
                            color = surfacePal.inkSecondary,
                            fontSize = 11.sp,
                        )
                    }
                }
                IconButton(onClick = onDismiss) {
                    WeReadLineIcon(
                        name = WeReadIconName.CLOSE,
                        tint = surfacePal.inkPrimary,
                        size = 20.dp,
                        contentDescription = "关闭替换净化",
                    )
                }
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePal.inkHairline)

            val editorTarget = editingRule
            if (editorTarget != null) {
                ReplaceRuleEditorPane(
                    initialRule = editorTarget,
                    defaultBookTitle = currentBookTitle,
                    onSave = { saved ->
                        onUpsertRule(saved)
                        editingRule = null
                        statusNotice = "已保存规则：${saved.name}"
                    },
                    onCancel = { editingRule = null },
                )
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    // Per-book quick bar when opened from inside Reader
                    if (currentBookId != null && onToggleBookReplaceEnabled != null) {
                        item {
                            OmniGroupedCard(
                                surfacePalette = surfacePal,
                                contentPadding = PaddingValues(14.dp),
                            ) {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = "本书启用替换净化",
                                                color = surfacePal.inkPrimary,
                                                fontSize = 14.sp,
                                                fontWeight = FontWeight.Medium,
                                            )
                                            if (currentBookTitle.isNotBlank()) {
                                                Text(
                                                    text = "当前书籍：《$currentBookTitle》",
                                                    color = surfacePal.inkSecondary,
                                                    fontSize = 12.sp,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            }
                                        }
                                        Switch(
                                            checked = bookReplaceEnabled,
                                            onCheckedChange = onToggleBookReplaceEnabled,
                                            colors = SwitchDefaults.colors(
                                                checkedThumbColor = Color.White,
                                                checkedTrackColor = surfacePal.accent,
                                            ),
                                        )
                                    }
                                    if (currentBookTitle.isNotBlank()) {
                                        WeReadTonalPillButton(
                                            text = "为本书新建规则",
                                            palette = pal,
                                            leadingIcon = WeReadIconName.PLUS,
                                            active = true,
                                            onClick = {
                                                val now = System.currentTimeMillis()
                                                editingRule = ReplaceRuleRecord(
                                                    id = "rr-$now",
                                                    name = "${currentBookTitle}净化",
                                                    groupName = "单书规则",
                                                    pattern = "",
                                                    replacement = "",
                                                    isRegex = true,
                                                    enabled = true,
                                                    scope = currentBookTitle,
                                                    excludeScope = "",
                                                    applyToTitle = false,
                                                    applyToContent = true,
                                                    sortOrder = activeRules.size * 10,
                                                    createdAt = now,
                                                    updatedAt = now,
                                                )
                                            },
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // Toolbar actions
                    item {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WeReadPrimaryPillButton(
                                text = "新建规则",
                                palette = pal,
                                leadingIcon = WeReadIconName.PLUS,
                                onClick = {
                                    val now = System.currentTimeMillis()
                                    editingRule = ReplaceRuleRecord(
                                        id = "rr-$now",
                                        name = "",
                                        groupName = selectedGroup,
                                        pattern = "",
                                        replacement = "",
                                        isRegex = true,
                                        enabled = true,
                                        sortOrder = activeRules.size * 10,
                                        createdAt = now,
                                        updatedAt = now,
                                    )
                                },
                            )
                            WeReadTonalPillButton(
                                text = "导入规则 JSON",
                                palette = pal,
                                onClick = { showImportPanel = !showImportPanel },
                            )
                            WeReadTonalPillButton(
                                text = "加载常用模板",
                                palette = pal,
                                onClick = {
                                    val presets = ReplaceRuleEngine.defaultPresetRules()
                                    onImportRules(presets)
                                    statusNotice = "已加载 ${presets.size} 条常用模板（默认关闭）"
                                },
                            )
                            WeReadTonalPillButton(
                                text = "导出 JSON",
                                palette = pal,
                                enabled = activeRules.isNotEmpty(),
                                onClick = {
                                    val json = ReplaceRuleEngine.exportReplaceRulesJson(activeRules)
                                    onExportJson(json)
                                    statusNotice = "已复制 ${activeRules.size} 条规则 JSON 到剪贴板"
                                },
                            )
                        }
                    }

                    statusNotice?.let { noticeText ->
                        item {
                            Text(
                                text = noticeText,
                                color = pal.accent,
                                fontSize = 12.sp,
                            )
                        }
                    }

                    // JSON import box
                    if (showImportPanel) {
                        item {
                            OmniGroupedCard(
                                surfacePalette = surfacePal,
                                contentPadding = PaddingValues(14.dp),
                            ) {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Text(
                                        text = "导入替换净化规则 JSON",
                                        color = surfacePal.inkPrimary,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                    OutlinedTextField(
                                        value = importRawJson,
                                        onValueChange = { importRawJson = it },
                                        placeholder = {
                                            Text("粘贴替换规则 JSON", color = surfacePal.inkSecondary, fontSize = 12.sp)
                                        },
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(100.dp),
                                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                        colors = OutlinedTextFieldDefaults.colors(
                                            focusedContainerColor = surfacePal.paperCanvas,
                                            unfocusedContainerColor = surfacePal.paperCanvas,
                                            focusedBorderColor = surfacePal.accent,
                                            unfocusedBorderColor = Color.Transparent,
                                            focusedTextColor = surfacePal.inkPrimary,
                                            unfocusedTextColor = surfacePal.inkPrimary,
                                        ),
                                    )
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Button(
                                            enabled = importRawJson.isNotBlank(),
                                            onClick = {
                                                val report = ReplaceRuleEngine.parseReplaceRulesJson(importRawJson)
                                                if (report.imported.isNotEmpty()) {
                                                    onImportRules(report.imported)
                                                }
                                                statusNotice = "已导入 ${report.imported.size} 条规则，忽略 ${report.rejectedCount} 条无效项"
                                                importRawJson = ""
                                                showImportPanel = false
                                            },
                                            shape = RoundedCornerShape(10.dp),
                                            colors = ButtonDefaults.buttonColors(containerColor = pal.accent, contentColor = Color.White),
                                        ) {
                                            Text("确认导入", fontSize = 12.sp)
                                        }
                                        TextButton(onClick = { showImportPanel = false }) {
                                            Text("取消", color = pal.secondaryText, fontSize = 12.sp)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Group pills
                    if (groups.isNotEmpty()) {
                        item {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                FilterChipPill(
                                    label = "全部分组",
                                    selected = selectedGroup.isEmpty(),
                                    onClick = { selectedGroup = "" },
                                )
                                for (g in groups) {
                                    FilterChipPill(
                                        label = g,
                                        selected = selectedGroup == g,
                                        onClick = { selectedGroup = if (selectedGroup == g) "" else g },
                                    )
                                }
                            }
                        }
                    }

                    // Rules list
                    if (visibleRules.isEmpty()) {
                        item {
                            OmniGroupedCard(
                                surfacePalette = surfacePal,
                                contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                            ) {
                                Text(
                                    text = "暂无净化规则",
                                    color = surfacePal.inkSecondary,
                                    fontSize = 13.sp,
                                )
                            }
                        }
                    } else {
                        items(visibleRules, key = { it.id }, contentType = { "replace_rule" }) { rule ->
                            val regexError = if (rule.isRegex) ReplaceRuleEngine.validateRegex(rule.pattern) else null
                            OmniGroupedCard(
                                surfacePalette = surfacePal,
                                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                                modifier = Modifier.omniPressable { editingRule = rule },
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column(
                                        modifier = Modifier
                                            .weight(1f)
                                            .padding(end = 10.dp),
                                        verticalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        ) {
                                            Text(
                                                text = rule.name.ifBlank { "未命名规则" },
                                                color = surfacePal.inkPrimary,
                                                fontSize = 14.sp,
                                                fontWeight = FontWeight.Medium,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            if (rule.groupName.isNotBlank()) {
                                                MiniTagBadge(text = rule.groupName, bg = surfacePal.paperCanvas, fg = surfacePal.inkSecondary)
                                            }
                                            MiniTagBadge(
                                                text = if (rule.isRegex) "正则" else "普通",
                                                bg = weReadAccentSoftBg(pal),
                                                fg = surfacePal.accent,
                                            )
                                        }
                                        Text(
                                            text = "匹配：${rule.pattern}",
                                            color = surfacePal.inkSecondary,
                                            fontSize = 12.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        if (rule.scope.isNotBlank()) {
                                            Text(
                                                text = "作用范围：${rule.scope}",
                                                color = surfacePal.inkSecondary,
                                                fontSize = 11.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                        if (regexError != null) {
                                            Text(
                                                text = "正则语法异常：$regexError",
                                                color = surfacePal.danger,
                                                fontSize = 11.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                    }
                                    Column(
                                        horizontalAlignment = Alignment.End,
                                        verticalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Switch(
                                            checked = rule.enabled,
                                            onCheckedChange = { checked -> onToggleRuleEnabled(rule.id, checked) },
                                            colors = SwitchDefaults.colors(
                                                checkedThumbColor = Color.White,
                                                checkedTrackColor = surfacePal.accent,
                                            ),
                                        )
                                        Text(
                                            text = "删除",
                                            color = surfacePal.danger,
                                            fontSize = 11.sp,
                                            modifier = Modifier
                                                .clickable { onDeleteRule(rule.id) }
                                                .padding(horizontal = 4.dp, vertical = 2.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ReplaceRuleEditorPane(
    initialRule: ReplaceRuleRecord,
    defaultBookTitle: String,
    onSave: (ReplaceRuleRecord) -> Unit,
    onCancel: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    var name by remember(initialRule.id) { mutableStateOf(initialRule.name) }
    var groupName by remember(initialRule.id) { mutableStateOf(initialRule.groupName) }
    var pattern by remember(initialRule.id) { mutableStateOf(initialRule.pattern) }
    var replacement by remember(initialRule.id) { mutableStateOf(initialRule.replacement) }
    var isRegex by remember(initialRule.id) { mutableStateOf(initialRule.isRegex) }
    var applyToContent by remember(initialRule.id) { mutableStateOf(initialRule.applyToContent) }
    var applyToTitle by remember(initialRule.id) { mutableStateOf(initialRule.applyToTitle) }
    var scope by remember(initialRule.id) { mutableStateOf(initialRule.scope) }
    var excludeScope by remember(initialRule.id) { mutableStateOf(initialRule.excludeScope) }
    var sampleInput by remember(initialRule.id) {
        mutableStateOf(
            "第一章 （求月票）测试正文\n请记住本站域名:example.com\n[[OMNI_IMG:fig_01|alt=插图请记住本站域名]]\n正文继续。",
        )
    }

    val regexError = remember(pattern, isRegex) {
        if (!isRegex) null else ReplaceRuleEngine.validateRegex(pattern)
    }

    val previewDraft = remember(
        initialRule.id, name, groupName, pattern, replacement, isRegex, applyToContent, applyToTitle, scope, excludeScope,
    ) {
        initialRule.copy(
            name = name.trim().ifEmpty { "未命名规则" },
            groupName = groupName.trim(),
            pattern = pattern,
            replacement = replacement,
            isRegex = isRegex,
            enabled = true,
            scope = scope.trim(),
            excludeScope = excludeScope.trim(),
            applyToTitle = applyToTitle,
            applyToContent = applyToContent,
        )
    }

    val previewResult = remember(sampleInput, previewDraft, defaultBookTitle) {
        val ctx = ReplaceRuleContext(
            bookTitle = defaultBookTitle.ifBlank { previewDraft.scope.split(",", "，").firstOrNull().orEmpty() },
            target = if (applyToContent) ReplaceRuleTarget.CONTENT else ReplaceRuleTarget.TITLE,
        )
        ReplaceRuleEngine.applyToText(sampleInput, listOf(previewDraft), ctx, revision = -1L)
    }

    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedContainerColor = pal.controlBg,
        unfocusedContainerColor = pal.controlBg,
        focusedBorderColor = pal.accent,
        unfocusedBorderColor = Color.Transparent,
        focusedTextColor = pal.primaryText,
        unfocusedTextColor = pal.primaryText,
    )

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = "编辑替换净化规则",
            color = pal.primaryText,
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold,
        )

        OutlinedTextField(
            value = name,
            onValueChange = { name = it },
            label = { Text("规则名称", fontSize = 12.sp) },
            singleLine = true,
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = groupName,
            onValueChange = { groupName = it },
            label = { Text("分组（可选）", fontSize = 12.sp) },
            singleLine = true,
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = pattern,
            onValueChange = { pattern = it },
            label = { Text("匹配规则", fontSize = 12.sp) },
            isError = regexError != null && pattern.isNotEmpty(),
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
        if (regexError != null && pattern.isNotEmpty()) {
            Text(
                text = "正则表达式无效：$regexError",
                color = Color(0xFFD93025),
                fontSize = 12.sp,
            )
        }
        OutlinedTextField(
            value = replacement,
            onValueChange = { replacement = it },
            label = { Text("替换为（留空表示删除）", fontSize = 12.sp) },
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = isRegex, onCheckedChange = { isRegex = it })
                Text("使用正则", color = pal.primaryText, fontSize = 13.sp)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = applyToContent, onCheckedChange = { applyToContent = it })
                Text("正文", color = pal.primaryText, fontSize = 13.sp)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = applyToTitle, onCheckedChange = { applyToTitle = it })
                Text("标题", color = pal.primaryText, fontSize = 13.sp)
            }
        }

        OutlinedTextField(
            value = scope,
            onValueChange = { scope = it },
            label = { Text("作用范围（留空全局）", fontSize = 12.sp) },
            singleLine = true,
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = excludeScope,
            onValueChange = { excludeScope = it },
            label = { Text("排除范围（可选）", fontSize = 12.sp) },
            singleLine = true,
            shape = RoundedCornerShape(10.dp),
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )

        // Live test sandbox card
        OmniGroupedCard(
            surfacePalette = surfacePal,
            contentPadding = PaddingValues(14.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "实时测试预览",
                        color = surfacePal.inkPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    val matched = previewResult.appliedRuleIds.isNotEmpty()
                    MiniTagBadge(
                        text = if (previewResult.invalidRuleIds.isNotEmpty()) {
                            "正则无效"
                        } else if (matched) {
                            "已命中替换"
                        } else {
                            "未命中"
                        },
                        bg = if (previewResult.invalidRuleIds.isNotEmpty()) Color(0xFFFFEBEE) else surfacePal.paperCanvas,
                        fg = if (previewResult.invalidRuleIds.isNotEmpty()) surfacePal.danger else if (matched) surfacePal.accent else surfacePal.inkSecondary,
                    )
                }
                OutlinedTextField(
                    value = sampleInput,
                    onValueChange = { sampleInput = it },
                    label = { Text("测试样本输入", fontSize = 11.sp) },
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.fillMaxWidth(),
                )
                Text(
                    text = "净化结果：",
                    color = surfacePal.inkSecondary,
                    fontSize = 12.sp,
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                        .background(surfacePal.paperCanvas)
                        .padding(10.dp),
                ) {
                    Text(
                        text = previewResult.text,
                        color = surfacePal.inkPrimary,
                        fontSize = 13.sp,
                    )
                }
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Button(
                enabled = pattern.isNotEmpty() && regexError == null,
                onClick = {
                    val now = System.currentTimeMillis()
                    onSave(previewDraft.copy(updatedAt = now))
                },
                shape = RoundedCornerShape(10.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = pal.accent,
                    contentColor = Color.White,
                ),
                modifier = Modifier.weight(1f),
            ) {
                Text("保存规则", fontSize = 14.sp)
            }
            OutlinedButton(
                onClick = onCancel,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier.weight(1f),
            ) {
                Text("取消", color = pal.primaryText, fontSize = 14.sp)
            }
        }
    }
}

@Composable
internal fun FilterChipPill(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
            .background(if (selected) weReadAccentSoftBg(pal) else surfacePal.paperSurface)
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                color = if (selected) surfacePal.accent else surfacePal.inkHairline,
                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
            )
            .omniPressable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp),
    ) {
        Text(
            text = label,
            color = if (selected) surfacePal.accent else surfacePal.inkPrimary,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
        )
    }
}

@Composable
internal fun MiniTagBadge(
    text: String,
    bg: Color,
    fg: Color,
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_XS))
            .background(bg)
            .padding(horizontal = 6.dp, vertical = 2.dp),
    ) {
        Text(
            text = text,
            color = fg,
            fontSize = 10.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
    }
}
