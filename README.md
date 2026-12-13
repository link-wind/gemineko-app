# GemiNeko App

基于 **Flutter（Android + macOS）** 的纯本地多媒体客户端，**零内置内容源、不依赖自建后端**。

- 详细架构、模块划分与里程碑见 [docs/DESIGN.md](docs/DESIGN.md)
- 工程约束与开发规范见 [AGENTS.md](AGENTS.md)

## 当前基座（M0）

- **Android + macOS 双端骨架与权限**：已预配置 macOS `network.client` / `network.server` 沙盒权限及 Android `INTERNET` / `usesCleartextTraffic`（供本机 `127.0.0.1` 去广告微代理使用）。
- **自适应双端导航壳**：`< 840px` 自动呈现底部导航栏，`≥ 840px` 自动切换桌面 `NavigationRail` 侧栏，支持明暗双主题与三频道色。
- **纯 Dart 核心协议与去广告模块**（移植自 `mangashelf` `0b72234`）：
  - `lib/core/hls/hls_ad_filter.dart`：纯文本 `.m3u8` 广告切片清洗（SCTE-35、≤90s 异源不连续块、40% 防误删护栏、RFC 8216 §5.2 AES-128 隐式 IV 补齐）；
  - `lib/core/hls/hls_local_proxy.dart`：进程内 `127.0.0.1` 随机令牌 HLS 去广告微代理（仅清洗清单，媒体分片直连 CDN）；
  - `lib/protocols/maccms/subscription_parser.dart` + `base58_codec.dart`：兼容 MoonTV `config.json`、TVBox `sites[]`、LibreTV `apis[]` 与 Base58 订阅解析。

## 本地验证

```bash
flutter analyze
flutter test
```

> 注：构建真机 macOS `.app` 需先从 App Store 安装 Xcode 并安装 CocoaPods；构建 Android APK 需安装 Android SDK。纯 Dart/Widget 分析与测试无需上述真机工具链即可运行。
