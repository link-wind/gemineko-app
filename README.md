# GemiNeko App

基于 **Flutter（Android + macOS + Windows）** 的纯本地多媒体客户端，**零内置内容源、不依赖自建后端**。

- 架构与模块设计：[docs/DESIGN.md](docs/DESIGN.md)
- 前端视觉与交互规范：[docs/UI_DESIGN.md](docs/UI_DESIGN.md)
- 工程约束与开发规范：[AGENTS.md](AGENTS.md)

## 核心特性

- **零内置源 & 自配规则仓库**：不内置任何第三方站点或默认仓库地址；支持导入 MoonTV、TVBox、LibreTV、Kazumi 规则、声明式漫画规则及 Base58 / Base64 订阅，并支持在「设置 → 规则仓库」添加自定义 Kazumi `index.json` 仓库或远程订阅链接，在线浏览、按需安装与版本更新检测。
- **自适应多端体验**：窄屏（`< 840px`）采用悬浮底岛与触控手势，宽屏（`≥ 840px`）采用侧栏、`⌘K` 命令面板、8:4 影院双栏与键盘快捷键；macOS 原生透明通顶标题栏与系统全屏联动。
- **进程内 HLS 去广告微代理**：仅在 `127.0.0.1` 随机端口清洗 `.m3u8` 广告分片（支持 SCTE-35、异源不连续块、40% 防误删护栏与 RFC 8216 §5.2 AES-128 隐式 IV 修复），视频分片 100% 直连 CDN。
- **沉浸播放、弹幕、Anime4K 与离线缓存**：基于 `media_kit` (libmpv)，支持本地 Canvas 弹幕、Anime4K 着色器预设、剧集沙盒断点续传离线下载与回环播放。
- **声明式漫画阅读器**：支持 HTML XPath 与结构化 JSON API 漫画源，提供条漫、单页、双页与首页单排及日漫 RTL 阅读模式。
- **纯本地存储与跨端同步**：本地 SQLite（Drift）存储，支持 JSON 一键备份恢复、用户自配 WebDAV 双向合并同步，以及 Bangumi 时刻表/片库与可选自填 TMDB Key 元数据增强。

## 下载安装

前往 [Releases](../../releases) 下载对应平台安装包：

- **Android**：推荐 `GemiNeko-*-android-arm64-v8a.apk`（主流设备），或 `android-universal.apk`（自 `v0.1.4` 起启用固定正式密钥签名，支持平滑覆盖升级）
- **macOS**：`macos-universal.dmg` / `macos-universal.zip`（未签名公证时若系统拦截，可执行 `xattr -cr /Applications/GemiNeko.app`）
- **Windows (x64)**：推荐下载 `GemiNeko-*-windows-x64-setup.exe` 一键安装（已内置 MSVC 运行库、SQLite 与 libmpv），也可下载 `windows-x64-portable.zip` 完整解压后运行 `GemiNeko.exe`

## 代码签名与开源协议（Code Signing Policy & License）

- **License**：[MIT License](LICENSE)
- **Code Signing Policy**：详见 [CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md)
  - Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org).
  - 纯本地离线优先客户端，零遥测、零内置内容源，详见隐私声明：[CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md#privacy-policy--隐私政策)。

## 本地验证与构建

```bash
flutter pub get
flutter analyze
flutter test
```

各平台 Release 构建命令（需对应平台工具链）：

```bash
flutter build apk --release --split-per-abi
flutter build macos --release
flutter build windows --release
```
