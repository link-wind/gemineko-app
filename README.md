<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="GemiNeko App Icon" />

# GemiNeko

**纯本地 · 零内置源 · 影视 / 番剧 / 漫画多端沉浸式客户端**

[![Release](https://img.shields.io/github/v/release/link-wind/gemineko-app?style=flat-square&color=38BDF8&label=Release)](https://github.com/link-wind/gemineko-app/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20macOS%20%7C%20Windows%20%7C%20HarmonyOS-181A20?style=flat-square)](#下载安装)
[![Flutter](https://img.shields.io/badge/Built%20with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Zero Built-in Sources](https://img.shields.io/badge/Sources-Zero%20Built--in-F43F5E?style=flat-square)](#核心特性)
[![License: MIT](https://img.shields.io/badge/License-MIT-22C55E?style=flat-square)](LICENSE)

[核心特性](#核心特性) · [视觉预览](#视觉预览) · [本地架构](#本地架构) · [下载安装](#下载安装) · [统一中转部署](#统一中转部署可选) · [本地构建](#本地验证与构建)

<br />

<img src="docs/images/hero-banner.jpg" width="100%" alt="GemiNeko 多端视觉印象图" />

<sub>桌面端纯沉浸影院与移动端多域发现 · 零内置源 · 纯本地离线优先</sub>

</div>

---

## 核心特性

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🧩 零内置源 & 自配规则仓库</h3>
      <p>代码、资源与默认数据库<strong>绝不内置任何第三方站点或默认订阅链接</strong>。支持导入 MoonTV、TVBox、LibreTV、Kazumi 规则、声明式漫画规则（JSON API / HTML XPath）及 Base58 / Base64 聚合订阅；在「设置 → 规则仓库」可接入自定义远程仓库，在线浏览、按需安装与版本更新检测。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🎬 纯沉浸影院播放 & 进程内 HLS 去广告</h3>
      <p>基于 <code>media_kit</code>（libmpv）打造无边框纯沉浸播放器，支持 Canvas 本地弹幕、Anime4K 着色器预设、剧集沙盒断点续传离线下载。内置仅监听 <code>127.0.0.1</code> 随机端口的 HLS 去广告微代理（SCTE-35、异源不连续块、40% 防误删护栏与 RFC 8216 AES-128 隐式 IV 修复），视频分片 100% 直连 CDN。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>📱 自适应多端交互与视觉体系</h3>
      <p>窄屏（<code>&lt; 840px</code>）采用悬浮液态玻璃底岛、重力感应横屏全屏与触控手势；宽屏（<code>≥ 840px</code>）提供极简侧栏、<code>⌘K</code> 全局命令面板、8:4 影院双栏、剧场模式（<code>W</code>）与完整键盘快捷键；macOS 原生透明通顶标题栏与系统全屏双向联动。内置 8 种情绪主题色、浅色 / 深色 / OLED 严格纯黑模式。</p>
    </td>
    <td width="50%" valign="top">
      <h3>📖 声明式多模式漫画阅读器</h3>
      <p>支持条漫无缝阅读（视口几何零跳页跟踪、并发限流与 503 自动重试）、单页、双页、首页单排与日漫 RTL 翻页模式；支持多章节分组（正篇 / 单行本 / 番外）切换、同源多节点健康度故障转移与有界内存缓存。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🌐 单入口统一网络中转（兼容 Clash）</h3>
      <p>「设置 → 网络与解析」仅保留一个统一中转入口：填入自建 <code>https://</code> 中转网关即可加密透明转发 TMDB / Bangumi / 豆瓣、需代理漫画源与应用更新；填入 <code>http://127.0.0.1:7890</code> 自动识别为本机 Clash 代理；国内影视源与视频播放流始终直连，支持一键「测试连接」与本机独立密钥存储。</p>
    </td>
    <td width="50%" valign="top">
      <h3>💾 纯本地存储、跨端同步与应用内更新</h3>
      <p>以本地 SQLite（Drift）为唯一事实来源，无专用自建后端、零遥测。支持 <code>.json</code> 配置文件一键导出/导入与自配 WebDAV 双向合并同步（明文备份自动隔离 TMDB Key、WebDAV 密码与中转密钥）；支持应用内流式检查下载与强制 <code>SHA256SUMS.txt</code> 校验升级。</p>
    </td>
  </tr>
</table>

---

## 视觉预览

<div align="center">

<img src="docs/images/showcase-desktop.jpg" width="100%" alt="GemiNeko 桌面端发现页与 8:4 纯沉浸影院播放器预览" />

<sub>宽屏自适应布局：多域海报墙发现页（左）与 8:4 无边框纯沉浸影院播放及快捷选集栏（右）</sub>

</div>

| 场景 | 设计与交互亮点 |
| --- | --- |
| **多域发现** | 影视（豆瓣免梯直连 / 可选 TMDB 片库）、番剧（Bangumi 每日新番时刻表 + 番剧片库）、漫画三域独立分流，点击海报一键跨源检索 |
| **全页沉浸详情** | 海报/剧照全页铺底，下滑顶栏保持纯透明无黑框遮挡；支持 50 集分段导航、线路切换、离线缓存与收藏追更进度条 |
| **纯沉浸播放** | 移除浮夸磨砂框，无边框边缘暗角控件 + 平直进度条；桌面支持 `Space` / 方向键 / `W` 剧场 / `F` 全屏 / `D` 弹幕 / `N` 下一集 |
| **OLED 严格纯黑** | 专门针对 OLED 屏幕定制 `#000000` 严格纯黑模式，全程零高斯模糊、零渐变光幕、零光学折射 |

---

## 本地架构

```mermaid
flowchart LR
    User["用户自配输入<br/>规则仓库 / 订阅 / 本地备份"] --> Core
    Relay["可选统一中转（单入口）<br/>自建 HTTPS 网关 或 本机 Clash"] -. "元数据 / 需代理源 / 更新" .-> Core

    subgraph Core["纯 Dart 协议与媒体内核（零 Flutter 依赖）"]
        Proto["MacCMS · Kazumi XPath<br/>声明式漫画 · 订阅解析"]
        Meta["TMDB · Bangumi · 豆瓣<br/>元数据缓存"]
        HLS["127.0.0.1 HLS 去广告微代理<br/>SCTE-35 · 40% 护栏 · AES-128 IV"]
    end

    Core --> DB[("本地 SQLite (Drift)<br/>片源 · 收藏 · 历史 · 缓存")]
    DB <--> Sync["JSON 文件 / 自配 WebDAV 双向同步"]
    Core --> UI["自适应多端 UI<br/>Android · macOS · Windows · HarmonyOS"]
```

- 架构与模块设计：[docs/DESIGN.md](docs/DESIGN.md)
- 前端视觉与交互规范：[docs/UI_DESIGN.md](docs/UI_DESIGN.md)
- 工程约束与开发规范：[AGENTS.md](AGENTS.md)

---

## 下载安装

前往 [GitHub Releases](https://github.com/link-wind/gemineko-app/releases/latest) 下载对应平台安装包（每次发布均附带 `SHA256SUMS.txt` 校验清单）：

| 平台 | 推荐安装包 | 说明 |
| --- | --- | --- |
| **Android** | `GemiNeko-*-android-arm64-v8a.apk` | 主流 64 位设备首选；亦提供 `armeabi-v7a` 与 `universal` 通用包，采用固定正式密钥签名支持平滑覆盖升级 |
| **macOS** | `GemiNeko-*-macos-universal.dmg` | Apple Silicon + Intel 通用包（亦提供 `.zip` 便携包）；未公证版本若被系统拦截，可执行 `xattr -cr /Applications/GemiNeko.app` |
| **Windows (x64)** | `GemiNeko-*-windows-x64-setup.exe` | 一键安装向导（内置 MSVC 运行库、SQLite 与 libmpv）；亦提供免安装 `portable.zip` 便携版 |
| **HarmonyOS NEXT** | 源码本地构建签名 HAP | 受系统侧载限制需使用个人开发者证书本地构建并通过 `hdc install` 安装 |

> **应用内自动更新**：Android / macOS / Windows 均支持在「设置 → 应用更新」一键检查更新、流式下载并强制核验 `SHA256SUMS.txt` 后拉起安装；HarmonyOS 端提供新版本日志提醒与发布页链接。

---

## 统一中转部署（可选）

如果需要在无本地代理环境下免梯子直连 TMDB、Bangumi、豆瓣、海外漫画源或 GitHub 应用更新，仓库内提供了零依赖 Node.js + Caddy 自动 HTTPS 一键部署模板（强制 `RELAY_TOKEN` 常量时间鉴权 + 严格 DNS/私网 SSRF 拦截），详见 [deploy/relay-server/README.md](deploy/relay-server/README.md)：

```bash
cd deploy/relay-server
cp .env.example .env      # 填入绑定到 VPS 的子域名 RELAY_DOMAIN 与随机密钥 RELAY_TOKEN
docker compose up -d      # Caddy 自动申请并续签免费 HTTPS 证书
```

部署完成后，在 GemiNeko **「设置 → 网络与解析 → 统一中转 / 代理地址」** 填入你的 `https://` 域名与密钥，点击 **「测试连接」** 通过后保存即可。

---

## 代码签名与开源协议（Code Signing Policy & License）

- **License**：[MIT License](LICENSE)
- **Code Signing Policy**：详见 [CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md)
  - Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org).
  - 纯本地离线优先客户端，零遥测、零内置内容源，详见隐私声明：[CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md#privacy-policy--隐私政策)。

---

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
