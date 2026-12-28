package com.omnireader.feature.ui.sync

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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.sync.StandardWebDavClient
import com.omnireader.core.sync.SyncCredentialStore
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniSurfacePalette
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

@Composable
fun WebDavSyncPanel(
    credentialStore: SyncCredentialStore,
    onConfigSaved: (WebDavConfig) -> Unit,
    onSyncNowClick: (suspend (WebDavConfig) -> String)? = null,
    backupSection: (@Composable () -> Unit)? = null,
    toolsSection: (@Composable () -> Unit)? = null,
    showHeader: Boolean = true,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val scope = rememberCoroutineScope()
    var baseUrl by remember { mutableStateOf("") }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var passwordVisible by remember { mutableStateOf(false) }
    var deviceId by remember { mutableStateOf("android-${UUID.randomUUID().toString().take(8)}") }
    var deviceName by remember { mutableStateOf("Android Device") }
    var syncProgress by remember { mutableStateOf(true) }
    var syncAnnotations by remember { mutableStateOf(true) }
    var syncSettings by remember { mutableStateOf(true) }
    var syncStats by remember { mutableStateOf(true) }
    var statusMessage by remember { mutableStateOf("填写 WebDAV 服务器地址并保存") }
    var isConnected by remember { mutableStateOf(false) }
    var suggestedFolders by remember { mutableStateOf<List<String>>(emptyList()) }
    var showHelpDialog by remember { mutableStateOf(false) }
    var lastSyncSummary by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }

    LaunchedEffect(credentialStore) {
        val loaded = credentialStore.load()
        if (loaded != null) {
            baseUrl = loaded.baseUrl
            username = loaded.username
            password = loaded.password
            deviceId = loaded.deviceId
            deviceName = loaded.deviceName
            syncProgress = loaded.syncProgress
            syncAnnotations = loaded.syncAnnotations
            syncSettings = loaded.syncSettings
            syncStats = loaded.syncStats
            isConnected = loaded.baseUrl.isNotBlank()
            statusMessage = if (loaded.baseUrl.isNotBlank()) "已加载配置（${loaded.deviceName}）" else "填写 WebDAV 服务器地址并保存"
        }
    }

    fun buildConfig(): WebDavConfig = WebDavConfig(
        baseUrl = baseUrl.trim(),
        username = username.trim(),
        password = password,
        deviceId = deviceId.trim().ifEmpty { "android-default" },
        deviceName = deviceName.trim().ifEmpty { "Android Device" },
        syncProgress = syncProgress,
        syncAnnotations = syncAnnotations,
        syncSettings = syncSettings,
        syncStats = syncStats,
    )

    val configured = baseUrl.isNotBlank()

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(
                    start = OmniSpacingTokens.INSET_DEFAULT,
                    end = OmniSpacingTokens.INSET_DEFAULT,
                    top = if (showHeader) OmniSpacingTokens.INSET_DEFAULT else OmniSpacingTokens.SPACE_050,
                    bottom = OmniSpacingTokens.INSET_SPACIOUS + 16.dp,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            if (showHeader) {
                Text(
                    text = "同步与备份",
                    color = surfacePal.inkPrimary,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                )
            }

            // 1. Compact Status & Primary Sync Card
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(8.dp)
                                    .clip(CircleShape)
                                    .background(
                                        when {
                                            isConnected -> Color(0xFF16A34A)
                                            configured -> surfacePal.accent
                                            else -> surfacePal.inkSecondary
                                        },
                                    ),
                            )
                            Text(
                                text = when {
                                    isConnected -> "WebDAV 已连通"
                                    configured -> "WebDAV 已配置"
                                    else -> "未配置 WebDAV"
                                },
                                color = surfacePal.inkPrimary,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                        if (onSyncNowClick != null) {
                            Button(
                                enabled = !busy && configured,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = surfacePal.accent,
                                    contentColor = Color.White,
                                    disabledContainerColor = surfacePal.paperElevated,
                                    disabledContentColor = surfacePal.inkSecondary,
                                ),
                                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 0.dp),
                                modifier = Modifier.height(32.dp),
                                onClick = {
                                    scope.launch {
                                        busy = true
                                        val cfg = buildConfig()
                                        credentialStore.save(cfg)
                                        onConfigSaved(cfg)
                                        statusMessage = "正在同步…"
                                        val res = onSyncNowClick(cfg)
                                        statusMessage = res
                                        lastSyncSummary = "${SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())} · $res"
                                        busy = false
                                    }
                                },
                            ) {
                                Text(
                                    text = if (busy) "同步中…" else "立即同步",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                    }
                    Text(
                        text = statusMessage,
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                    )
                    if (lastSyncSummary.isNotBlank()) {
                        Text(
                            text = "上次同步：$lastSyncSummary",
                            color = surfacePal.accent,
                            fontSize = 12.sp,
                        )
                    }
                }
            }

            // 2. Server Configuration Card (clean inline-label rows)
            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 4.dp, top = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = "WebDAV 服务器",
                    color = surfacePal.inkSecondary,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
                Box(
                    modifier = Modifier
                        .size(20.dp)
                        .clip(CircleShape)
                        .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.inkSecondary.copy(alpha = 0.6f), CircleShape)
                        .clickable(role = Role.Button) { showHelpDialog = true },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "?",
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(0.dp),
            ) {
                InlineFormFieldRow(
                    label = "服务器地址",
                    value = baseUrl,
                    placeholder = "https://dav.jianguoyun.com/dav/",
                    keyboardType = KeyboardType.Uri,
                    onValueChange = {
                        baseUrl = it
                        if (suggestedFolders.isNotEmpty()) suggestedFolders = emptyList()
                    },
                )
                if (suggestedFolders.isNotEmpty()) {
                    @OptIn(ExperimentalLayoutApi::class)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(
                                start = OmniSpacingTokens.INSET_DEFAULT,
                                end = OmniSpacingTokens.INSET_DEFAULT,
                                bottom = OmniSpacingTokens.SPACE_100,
                            ),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(
                            text = "检测到共享文件夹，点击自动填入：",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            suggestedFolders.forEach { folder ->
                                val pillShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)
                                Box(
                                    modifier = Modifier
                                        .clip(pillShape)
                                        .background(surfacePal.paperElevated)
                                        .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.accent.copy(alpha = 0.5f), pillShape)
                                        .clickable(role = Role.Button) {
                                            val cleanBase = baseUrl.trim().trimEnd('/')
                                            baseUrl = "$cleanBase/$folder/"
                                            suggestedFolders = emptyList()
                                            scope.launch {
                                                val cfg = buildConfig()
                                                credentialStore.save(cfg)
                                                onConfigSaved(cfg)
                                                statusMessage = "已选择 /$folder/，点击「测试连接」验证写入权限"
                                            }
                                        }
                                        .padding(horizontal = 12.dp, vertical = 5.dp),
                                ) {
                                    Text(
                                        text = "/$folder",
                                        color = surfacePal.accent,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                            }
                        }
                    }
                }
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                InlineFormFieldRow(
                    label = "账号",
                    value = username,
                    placeholder = "用户名 / 账号邮箱",
                    onValueChange = { username = it },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                InlineFormFieldRow(
                    label = "应用密码",
                    value = password,
                    placeholder = "应用专用密码",
                    isPassword = !passwordVisible,
                    trailingActionLabel = if (passwordVisible) "隐藏" else "显示",
                    onTrailingActionClick = { passwordVisible = !passwordVisible },
                    onValueChange = { password = it },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                InlineFormFieldRow(
                    label = "设备名称",
                    value = deviceName,
                    placeholder = "本机设备名",
                    onValueChange = { deviceName = it },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(
                            horizontal = OmniSpacingTokens.INSET_DEFAULT,
                            vertical = OmniSpacingTokens.INSET_COMPACT,
                        ),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    Box(modifier = Modifier.weight(1f)) {
                        WeReadTonalPillButton(
                            text = "保存配置",
                            palette = pal,
                            enabled = !busy && configured,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = {
                                scope.launch {
                                    busy = true
                                    val cfg = buildConfig()
                                    credentialStore.save(cfg)
                                    onConfigSaved(cfg)
                                    statusMessage = "已保存配置"
                                    busy = false
                                }
                            },
                        )
                    }
                    Box(modifier = Modifier.weight(1f)) {
                        WeReadTonalPillButton(
                            text = "测试连接",
                            palette = pal,
                            active = true,
                            enabled = !busy && configured,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = {
                                scope.launch {
                                    busy = true
                                    statusMessage = "正在检测连接…"
                                    val cfg = buildConfig()
                                    credentialStore.save(cfg)
                                    onConfigSaved(cfg)
                                    val probe = runCatching { StandardWebDavClient(cfg).probeConnection() }
                                        .getOrElse { err ->
                                            com.omnireader.core.sync.WebDavProbeResult(
                                                connected = false,
                                                message = "连接异常：${err.message?.takeIf { it.isNotBlank() } ?: "请检查网络或证书状态"}",
                                            )
                                        }
                                    isConnected = probe.connected && probe.writable
                                    suggestedFolders = if (probe.needsSubpath) probe.folders else emptyList()
                                    statusMessage = probe.message.ifBlank {
                                        if (probe.connected) "连接成功" else "连接失败，请检查地址与账号"
                                    }
                                    busy = false
                                }
                            },
                        )
                    }
                }
            }

            // 3. Sync Scope Toggles Card
            SyncSectionLabel("同步内容")
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(0.dp),
            ) {
                SyncScopeRow(
                    label = "阅读进度",
                    subtitle = "跨端同步阅读位置",
                    checked = syncProgress,
                    onCheckedChange = {
                        syncProgress = it
                        val cfg = buildConfig()
                        scope.launch {
                            credentialStore.save(cfg)
                            onConfigSaved(cfg)
                        }
                    },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                SyncScopeRow(
                    label = "书签与笔记",
                    subtitle = "合并书签、划线与批注",
                    checked = syncAnnotations,
                    onCheckedChange = {
                        syncAnnotations = it
                        val cfg = buildConfig()
                        scope.launch {
                            credentialStore.save(cfg)
                            onConfigSaved(cfg)
                        }
                    },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                SyncScopeRow(
                    label = "排版偏好",
                    subtitle = "同步主题、字号与翻页方式",
                    checked = syncSettings,
                    onCheckedChange = {
                        syncSettings = it
                        val cfg = buildConfig()
                        scope.launch {
                            credentialStore.save(cfg)
                            onConfigSaved(cfg)
                        }
                    },
                )
                HorizontalDivider(
                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = surfacePal.inkHairline,
                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                )
                SyncScopeRow(
                    label = "阅读时长",
                    subtitle = "合并各设备阅读时长",
                    checked = syncStats,
                    onCheckedChange = {
                        syncStats = it
                        val cfg = buildConfig()
                        scope.launch {
                            credentialStore.save(cfg)
                            onConfigSaved(cfg)
                        }
                    },
                )
            }

            // 4. Local Backup Section
            if (backupSection != null) {
                SyncSectionLabel("本地备份")
                backupSection()
            }

            // 5. Optional Transfer Tools Section (SplitPane)
            if (toolsSection != null) {
                SyncSectionLabel("传书与书库")
                toolsSection()
            }

            Spacer(modifier = Modifier.height(OmniSpacingTokens.SPACE_100))
        }
    }

    if (showHelpDialog) {
        AlertDialog(
            onDismissRequest = { showHelpDialog = false },
            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
            containerColor = surfacePal.paperSurface,
            titleContentColor = surfacePal.inkPrimary,
            textContentColor = surfacePal.inkSecondary,
            title = {
                Text(
                    text = "WebDAV 连接教程",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = surfacePal.inkPrimary,
                )
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "1. 坚果云等网盘\n地址填 https://dav.jianguoyun.com/dav/，账号填注册邮箱，密码必须在网页端「账户信息 → 安全选项」生成应用专用密码（非登录密码）。",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                    )
                    Text(
                        text = "2. 群晖 / 飞牛 / QNAP 等 NAS\n根目录通常不可直接创建文件夹。可先填 http://NAS地址:5005 后点「测试连接」，自动选择下方探测到的共享文件夹（如 /home/ 或 /books/）。",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                    )
                    Text(
                        text = "3. 权限与网络\n确保该账号拥有对应共享文件夹的读写权限；局域网地址需保证手机与 NAS 在同一网络。",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { showHelpDialog = false }) {
                    Text("知道了", color = surfacePal.accent, fontWeight = FontWeight.SemiBold)
                }
            },
        )
    }
}

@Composable
private fun SyncSectionLabel(text: String) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Text(
        text = text,
        color = surfacePal.inkSecondary,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        modifier = Modifier.padding(start = 4.dp, top = 4.dp),
    )
}

@Composable
private fun InlineFormFieldRow(
    label: String,
    value: String,
    placeholder: String,
    keyboardType: KeyboardType = KeyboardType.Text,
    isPassword: Boolean = false,
    trailingActionLabel: String? = null,
    onTrailingActionClick: (() -> Unit)? = null,
    onValueChange: (String) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = 12.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            color = surfacePal.inkSecondary,
            fontSize = 13.sp,
            modifier = Modifier.width(76.dp),
        )
        Box(
            modifier = Modifier.weight(1f),
            contentAlignment = Alignment.CenterStart,
        ) {
            if (value.isEmpty()) {
                Text(
                    text = placeholder,
                    color = surfacePal.inkSecondary.copy(alpha = 0.65f),
                    fontSize = 14.sp,
                    maxLines = 1,
                )
            }
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                textStyle = TextStyle(
                    color = surfacePal.inkPrimary,
                    fontSize = 14.sp,
                ),
                cursorBrush = SolidColor(surfacePal.accent),
                visualTransformation = if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(
                    keyboardType = keyboardType,
                    autoCorrectEnabled = false,
                ),
                modifier = Modifier.fillMaxWidth(),
            )
        }
        if (trailingActionLabel != null && onTrailingActionClick != null) {
            Text(
                text = trailingActionLabel,
                color = surfacePal.accent,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                modifier = Modifier
                    .clickable(role = Role.Button, onClick = onTrailingActionClick)
                    .padding(start = 8.dp),
            )
        }
    }
}

@Composable
private fun SyncScopeRow(
    label: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = OmniSpacingTokens.INSET_DEFAULT,
                vertical = 10.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 12.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = label,
                color = surfacePal.inkPrimary,
                fontSize = 14.sp,
            )
            Text(
                text = subtitle,
                color = surfacePal.inkSecondary,
                fontSize = 12.sp,
            )
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = surfacePal.accent,
                uncheckedThumbColor = Color.White,
                uncheckedTrackColor = surfacePal.inkHairline,
            ),
        )
    }
}
