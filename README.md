# 境阅 · OmniReader

> 跨平台双端原生电子书阅读器（**Android** Jetpack Compose + **HarmonyOS** ArkUI API 26+），采用纸墨美学设计、全格式多引擎阅读架构与跨端统一数据契约。
>
> 💖 作者 **Oearawa** 已正式入驻爱发电：[https://afdian.com/a/oearawa](https://afdian.com/a/oearawa)

## 核心特性

- **全格式多引擎阅读架构（支持 6 种本地格式：`TXT / EPUB / MOBI / AZW3 / FB2 / PDF`）**
  - **自研 120Hz 原生 Canvas 分页引擎**：覆盖 TXT 及流式电子书的净化排版模式，支持仿真卷页（3D 曲面书脊）、平移、滚动与无动画翻页，支持横竖屏单双栏无缝切换、标点避头尾、首行缩进、简繁转换、正文替换净化规则与音量键翻页。
  - **多格式流式容器与原版排版引擎**：通过 `ReflowableBookUnpacker` 与 `foliate-js` 跨端共享运行时，原生支持 **EPUB / MOBI / AZW3 / FB2** 精品原版排版、插图大图预览、标准 CFI 定位与多色划线批注。
  - **HarmonyOS `@kit.ReaderKit` 引擎集成**：鸿蒙端支持按需懒加载官方 `ReaderKit` 渲染宿主（与自研引擎并存，不拖慢冷启动）。
  - **原生 PDF 阅读引擎**：Android `androidx.pdf` 与 HarmonyOS `@kit.PDFKit` 原生集成。
- **独立核心引擎模块**
  - **WebDAV 跨端同步引擎**（`core-sync` / `core_sync`）：支持阅读进度、书签/划线笔记、排版偏好与阅读时长统计跨端同步，冲突提示不静默覆盖；同时支持本地 `.zip` 完整备份与还原、局域网 Wi-Fi 浏览器传书、OPDS 1.2 在线书库、自定义字体（`.ttf`/`.otf`）与自定义配色主题。
  - **TTS 听书引擎 & 书内全文检索引擎**（`feature-tts` / `TtsPlaybackEngine`、`BookSearchEngine`）：支持系统 TTS 朗读、定时关闭、媒体会话联动、朗读跳过规则、全书异步全文检索，以及阅读时长统计与日历热力图。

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

# 2. Android 单元测试与 Debug/Release 构建
cd android
./gradlew :core-model:testDebugUnitTest :feature-ui:testDebugUnitTest
./gradlew :app:assembleDebug

# 3. HarmonyOS HAP 构建
cd harmonyos
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

### 本地签名配置说明（不随仓库分发）
- **Android Release 签名**：通过环境变量或 Gradle 属性 `OMNI_STORE_FILE`、`OMNI_STORE_PASSWORD`、`OMNI_KEY_ALIAS`、`OMNI_KEY_PASSWORD` 配置，未设置时构建脚本会自动回退至本地未跟踪的签名配置。
- **HarmonyOS 签名**：请在 DevEco Studio 中打开 `harmonyos/` 并通过 Project Structure 配置您自己的本地签名证书（`harmonyos/build-profile.json5` 中的 `signingConfigs` 默认为空）。

## 更新日志（v1.1.0）

- **纸张背面哑光纹理重做（去塑料感）**：移除生硬高光条纹，改为柔和多段暖调哑光漫反射过渡；新增可平铺 `128×128` 纸张纤维颗粒纹理（`BitmapShader` / `ShaderEffect` `REPEAT`），绑定翻页镜像坐标系随书页卷动；调整纸背底色占比并柔化背面透字效果。
- **修复书页一角折起时的起手跳变**：解决绝对坐标锚定导致的折痕线截距放大问题，双端起手折角平滑跟手。
- **修复小角度折角抖动与 180° 翻转跳变**：限制 `TOP` / `BOTTOM` 区域 `ay` 相对 `fy` 的越界方向；为 `MIDDLE` 区域加入 `C¹` 软拐点阻尼（`0.12 + 0.60 * smoothstep`）；为小幅起折引入渐进式倾斜角上限（`smoothstep`），并将取消回弹改为线性收束（`yRaw = t`）。

## 支持作者

作者 **Oearawa** 已正式入驻爱发电，欢迎访问创作者主页：

- 爱发电主页：[https://afdian.com/a/oearawa](https://afdian.com/a/oearawa)

> 说明：境阅（OmniReader）全部功能免费提供，赞助完全基于自愿，不会解锁任何额外功能或特权，感谢你的支持。

## 许可协议

本项目采用 **[MIT + No Capture License (MITNC-1.1)](./LICENSE)**（`LicenseRef-MITNC-1.1`，Source-Available License）发布。详情请查阅根目录 [LICENSE](./LICENSE) 文件。
