# 境阅 · OmniReader

> 跨平台双端原生电子书阅读器（**Android** Jetpack Compose + **HarmonyOS** ArkUI API 26+），采用纸墨美学设计、全格式多引擎阅读架构与跨端统一数据契约。
>
> 当前版本：**v1.3.0**
>
> 💖 作者 **Oearawa** 已正式入驻爱发电：[https://afdian.com/a/oearawa](https://afdian.com/a/oearawa)

## 核心特性

- **全格式多引擎阅读架构（支持 6 种本地格式：`TXT / EPUB / MOBI / AZW3 / FB2 / PDF`）**
  - **自研 120Hz 原生 Canvas 分页引擎**：覆盖 TXT 及流式电子书的净化排版模式，支持仿真卷页（3D 曲面书脊）、平移、滚动与无动画翻页，支持横竖屏单双栏无缝切换、标点避头尾、首行缩进、简繁转换、正文替换净化规则与音量键翻页。
  - **多格式流式容器与原版排版引擎**：通过 `ReflowableBookUnpacker` 与 `foliate-js` 跨端共享运行时，原生支持 **EPUB / MOBI / AZW3 / FB2** 精品原版排版、插图大图预览与标准 CFI 定位。
  - **HarmonyOS `@kit.ReaderKit` 引擎集成**：鸿蒙端支持按需懒加载官方 `ReaderKit` 渲染宿主（与自研引擎并存，不拖慢冷启动）。
  - **原生 PDF 阅读引擎**：Android `androidx.pdf` 与 HarmonyOS `@kit.PDFKit` 原生集成。
- **划词笔记与知识管理**
  - **沉浸式划词交互**：毛玻璃悬浮选词菜单自动避让选中段落，拖动选区至页尾支持自动跨页续选，提供多色标记、直线/波浪线批注与想法记录。
  - **全局笔记中心**：支持按书籍与全部条目双视图浏览、颜色与标签筛选、每日回顾卡片、金句分享卡以及 Markdown 一键导出。
- **纸墨美学与全局主题系统**
  - 双端统一设计原语（分组卡片、指标卡片、筛选胶囊与空状态组件）与多套全局主题（宣纸、青瓷、暖纸、深色等），覆盖书架、阅读统计与日历热力图、笔记中心与设置全链路实时联动。
- **传书书库、跨端同步与辅助引擎**
  - **独立「传书与书库」管理**：内置本地书籍导入与局域网 Wi-Fi 浏览器传书，统一管理支持格式与书库状态。
  - **WebDAV 跨端同步与本地备份**（`core-sync` / `core_sync`）：支持阅读进度、书签/划线笔记、排版偏好与阅读时长统计跨端同步，冲突提示不静默覆盖；支持本地 `.zip` 完整备份与还原、自定义字体（`.ttf`/`.otf`）与自定义配色主题。
  - **TTS 听书、全文检索与阅读统计**（`feature-tts` / `TtsPlaybackEngine`、`BookSearchEngine`）：支持系统 TTS 朗读、音调质感调节、在读句子精准高亮与跟随翻页、后台播放开关、定时关闭、媒体会话联动、预设与自定义关键词/正则跳过规则、全书异步全文检索，以及阅读时长统计与日历热力图。

## 仓库结构

```text
.
├── android/            # Android 多模块 Gradle 工程 (Kotlin / Jetpack Compose)
│   ├── app/
│   ├── core-design/
│   ├── core-model/
│   ├── core-persistence/
│   ├── core-sync/
│   ├── engine-reader/
│   ├── feature-settings/
│   ├── feature-transfer-sync/
│   ├── feature-tts/
│   └── feature-ui/
├── harmonyos/          # HarmonyOS 多模块 Hvigor 工程 (ArkTS / ArkUI API 26+)
│   ├── entry/
│   ├── core_model/
│   ├── core_sync/
│   └── engine_reader/
├── shared/             # 跨端 JSON Schema 契约、一致性测试向量与共享 EPUB 运行时
└── harness/            # 跨端校验脚本与真机自动化审计工具
```

## 本地构建

### 环境要求
- **Shared**：Node.js 18+
- **Android**：JDK 17+、Android SDK（compileSdk 35）、Gradle 8.9（工程内置 Wrapper）
- **HarmonyOS**：DevEco Studio（HarmonyOS SDK API 26+、Hvigor / OHPM）

### 构建与测试命令

```bash
# 1. 跨端契约与测试向量校验
cd shared && npm install && npm test

# 2. Android 单元测试与无签名 Release APK 构建
cd android
./gradlew :core-model:testDebugUnitTest :feature-ui:testDebugUnitTest
./gradlew :app:assembleRelease -POMNI_UNSIGNED=true --no-daemon

# 3. HarmonyOS 无签名 Release HAP 构建
cd harmonyos
hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon
```

### 本地签名配置说明（不随仓库分发）
- **Android Release 签名**：通过环境变量或 Gradle 属性 `OMNI_STORE_FILE`、`OMNI_STORE_PASSWORD`、`OMNI_KEY_ALIAS`、`OMNI_KEY_PASSWORD` 配置；传入 `-POMNI_UNSIGNED=true` 时生成未签名 Release APK（`app-release-unsigned.apk`）。
- **HarmonyOS 签名**：`harmonyos/build-profile.json5` 中的 `signingConfigs` 默认为空，直接构建输出未签名 HAP（`entry-default-unsigned.hap`）；如需真机安装，请在 DevEco Studio 的 Project Structure 中配置您自己的本地签名证书。

## 支持作者

作者 **Oearawa** 已正式入驻爱发电，欢迎访问创作者主页：

- 爱发电主页：[https://afdian.com/a/oearawa](https://afdian.com/a/oearawa)

> 说明：境阅（OmniReader）全部功能免费提供，赞助完全基于自愿，不会解锁任何额外功能或特权，感谢你的支持。

## 许可协议

本项目采用 **[MIT + No Capture License (MITNC-1.1)](./LICENSE)**（`LicenseRef-MITNC-1.1`，Source-Available License）发布。详情请查阅根目录 [LICENSE](./LICENSE) 文件。
