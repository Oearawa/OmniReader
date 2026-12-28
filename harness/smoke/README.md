# OmniReader 真机与模拟器端到端冒烟回归脚本（`harness/smoke/`）

本目录用于沉淀 Android 真机与 HarmonyOS 模拟器的全链路端到端冒烟回归，**不纳入离线门禁 `./harness/verify.sh --scope all`**，仅在连接设备后按需执行。所有运行产物（UI XML/JSON、截屏、请求日志）统一输出至仓库根目录 `.tmp/smoke/<timestamp>_<suite>/`（已在 `.gitignore` 中忽略）。

---

## 前置条件

1. **Node.js 20+**（用于执行 `.mjs` 脚本；Windows 推荐在 Git Bash 或 PowerShell 中运行）。
2. **Android 真机准备**：
   - 开启「开发者选项」→「USB 调试」或「无线调试」，确保 `adb devices` 中存在在线 `device`（支持 USB 序列号、`IP:Port` 以及 `_adb-tls-connect._tcp` mDNS 序列号）。
   - 已安装 Debug 包 `com.omnireader.app`（`android/app/src/debug` 仅对 `127.0.0.1` / `localhost` 放行本地测试 WebDAV 明文 HTTP）。
   - 书架中已导入测试书籍：《龙族》（以及《献给阿尔吉侬的花束》等第二本对比书）。
3. **HarmonyOS 模拟器准备**：
   - 在 DevEco Studio 启动本地 HarmonyOS 模拟器（默认目标 `127.0.0.1:5555`，可通过 `hdc list targets` 确认）。
   - 使用本地调试签名编译安装 Debug 包 `com.omnireader.harmony`（注意：`harmonyos/build-profile.json5` 本机调试签名配置保持不入库）。
   - 书架中已导入同源《龙族》及《献给阿尔吉侬的花束》EPUB；跨端 WebDAV 测试时需保证两端《龙族》文件局部哈希一致（同源文件）。

---

## 一键运行命令

### 1. Android 真机 EPUB + 排版恢复 + TTS 全链路冒烟
```bash
node harness/smoke/android_smoke.mjs
# 可选参数：--serial <adb_serial> --book 龙族
```
覆盖：冷启动开书 → 章内/跨章点击滑动翻页 → 书内 HTML 目录链接跳转 → 调大字号强杀冷启动恢复 → HUD 听书（TTS 浮窗播放/暂停/继续/倍速/定时/关闭）→ 返回退出 `logcat` 零崩溃/零 JS 报错/零 `ServiceConnectionLeaked`。

### 2. HarmonyOS 模拟器 ArkWeb 渲染 + 交互 + 防黑屏冒烟
```bash
node harness/smoke/harmony_smoke.mjs
# 可选参数：--target 127.0.0.1:5555 --book 龙族 --other-book 献给阿尔吉侬
```
覆盖：冷启动开书与 RGB 防纯黑校验 → 书内 HTML 目录直达与章内/跨章翻页 → 中区点击收起 HUD 且不翻页 → 长按选区与取消选区（零 `paginator.js` 报错）→ 深色+调字号强杀冷启动 → 切浅色与切书重开校验。

### 3. 双端 WebDAV 跨设备同步闭环冒烟
```bash
node harness/smoke/webdav_sync_smoke.mjs
# 可选参数：--serial <adb_serial> --target 127.0.0.1:5555 --book 龙族 --port 18080
```
自动启动本地临时 WebDAV Server 并配置 `adb reverse` + `hdc rport`，依次验证「Android 推进上传 → 鸿蒙开书冲突横幅跳转」与「鸿蒙推进上传 → Android 重开冲突横幅跳转（零旧进度覆盖）」，结束或异常退出均在 `finally` 中自动停服、清理临时数据并清理双端转发隧道。

### 4. 双端 TXT 离屏三槽位缓存 + 5 种 `PageDelegate` 冒烟
```bash
node harness/smoke/txt_smoke.mjs
# 可选参数：--platform all|android|harmony --serial <adb_serial> --target 127.0.0.1:5555 --book <书名关键词>
```
覆盖：TXT 书籍开启与三套主题（浅色/护眼/深色）高分屏渲染校验 → 字号重排与三槽位缓存失效 → 5 种翻页模式（`覆盖`/`平移`/`仿真`/`滚动`/`无动画`）中段拖帧、`Scroll` 无透明度泄漏（`globalAlpha`）及跨章接缝回滚/推进 → `仿真 + 深色 + 字号` 强杀冷启动首帧恢复 → TXT「听书」TTS 播放/暂停/关闭与返回书架零崩溃/零报错。

---

## 环境变量覆盖（可选）
- `ADB_PATH`：显式指定 `adb` / `adb.exe` 路径（未设置时自动探测 `ANDROID_HOME` / Windows 默认 SDK 路径）。
- `HDC_PATH`：显式指定 `hdc` / `hdc.exe` 路径（未设置时自动探测 `DEVECO_SDK_HOME` / DevEco Studio 默认路径）。
