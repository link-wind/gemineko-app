<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="GemiNeko" />

<h1>GemiNeko</h1>

<p>纯本地、零内置源的跨平台影视 / 番剧 / 漫画客户端。</p>

<p>
  <a href="https://github.com/link-wind/gemineko-app/releases/latest"><img src="https://img.shields.io/github/v/release/link-wind/gemineko-app?style=flat-square&color=181A20&label=Release" alt="Release" /></a>
  <img src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Platform-Android%20%7C%20macOS%20%7C%20Windows%20%7C%20HarmonyOS-38BDF8?style=flat-square" alt="Platform" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/link-wind/gemineko-app?style=flat-square&color=22C55E" alt="License" /></a>
</p>

<p>
  <a href="#屏幕截图">屏幕截图</a> ·
  <a href="#下载安装">下载安装</a> ·
  <a href="#功能一览">功能一览</a> ·
  <a href="#高阶配置与构建">中转与构建</a> ·
  <a href="docs/DESIGN.md">架构文档</a>
</p>

<br />

<img src="docs/images/hero-banner.jpg" width="100%" alt="GemiNeko Key Visual" />

</div>

## 简介

GemiNeko 基于 **Flutter** 与 **libmpv (`media_kit`)** 构建，所有数据仅保存在本地 SQLite，不依赖任何自建后端，也不内置任何第三方内容源。你可以自由导入规则与订阅，在桌面端与移动端获得统一、克制、无干扰的观影与阅读体验。

## 屏幕截图

### 桌面端

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/screen-desktop-dark.png" alt="桌面端深色发现页" /><br />
      <sub>曜石深色 · 多域发现</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/screen-desktop-light.png" alt="桌面端浅色发现页" /><br />
      <sub>晨雾浅色 · 极简白昼</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/screen-desktop-detail.png" alt="桌面端全页沉浸详情页" /><br />
      <sub>全页海报沉浸详情 · 透明顶栏</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/screen-desktop-player.png" alt="桌面端 8:4 纯沉浸影院播放器" /><br />
      <sub>8:4 纯沉浸影院播放 · 无框控制栏</sub>
    </td>
  </tr>
</table>

### 移动端

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/images/screen-mobile-discover.png" alt="移动端发现页与悬浮底岛" /><br />
      <sub>多域发现 · 悬浮底岛</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/screen-mobile-detail.png" alt="移动端全页沉浸详情页" /><br />
      <sub>全页沉浸详情 · 追更进度</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/screen-mobile-manga.png" alt="移动端声明式条漫阅读器" /><br />
      <sub>声明式漫画 · 条漫长滑</sub>
    </td>
  </tr>
</table>

## 下载安装

前往 [GitHub Releases](https://github.com/link-wind/gemineko-app/releases/latest) 获取最新安装包，每次发布均附带 `SHA256SUMS.txt` 校验清单：

| 平台 | 推荐安装包 | 说明 |
| --- | --- | --- |
| **Android** | `GemiNeko-*-android-arm64-v8a.apk` | 64 位设备首选；另提供 `armeabi-v7a` 与 `universal` 通用包，正式签名支持平滑覆盖升级 |
| **macOS** | `GemiNeko-*-macos-universal.dmg` | Apple Silicon + Intel 通用包（另提供 `.zip`）；若系统拦截未公证应用，执行 `xattr -cr /Applications/GemiNeko.app` |
| **Windows (x64)** | `GemiNeko-*-windows-x64-setup.exe` | 一键安装向导（内置运行库与 libmpv）；另提供免安装 `portable.zip` |
| **HarmonyOS NEXT** | 本地签名构建 HAP | 受系统侧载限制需通过个人开发者证书本地构建并 `hdc install` 安装 |

> Android / macOS / Windows 均支持应用内自动检查更新、流式下载与强制 SHA-256 校验；HarmonyOS 提供更新日志提醒与发布页链接。

## 功能一览

- **零内置源与多格式导入**
  - 支持 MacCMS、MoonTV、TVBox、LibreTV、Kazumi XPath、声明式漫画（JSON API / HTML XPath）与 Base58 / Base64 订阅
  - 内置自定义「规则仓库」管理，支持在线浏览、一键安装与版本更新检测
- **纯沉浸影院播放**
  - 基于 `media_kit`（libmpv），无框纯沉浸控制栏、倍速、手势调节、桌面 8:4 影院双栏与剧场模式（`W`）
  - 进程内 `127.0.0.1` HLS 去广告微代理（SCTE-35、异源不连续块、40% 防误删护栏与 AES-128 隐式 IV 修复），分片 100% 直连 CDN
  - 支持本地 Canvas 弹幕、Anime4K 实时着色器超分、剧集沙盒断点续传离线缓存
- **多模式漫画阅读器**
  - 支持条漫无缝长滑（视口几何零跳页、并发限流与 503 重试）、单页、双页、首页单排与日漫 RTL
  - 支持多章节分组切换、同源多节点健康度故障转移与有界内存缓存
- **多域发现与极简外观**
  - 影视（豆瓣免梯直连 / 可选 TMDB 片库）、番剧（Bangumi 时刻表 + 片库）、漫画三域独立分流
  - 窄屏悬浮液态玻璃底岛；宽屏侧栏、`⌘K` 全局命令面板与 macOS 原生透明通顶标题栏
  - 跟随系统 / 曜石深色 / OLED 严格纯黑 / 晨雾浅色四档外观，8 套情绪主题色 + 自定义取色
- **单入口统一网络中转与本地同步**
  - 「设置 → 网络与解析」单一中转入口：填 `https://` 走自建透明中转网关，填 `http://127.0.0.1:7890` 自动兼容本机 Clash，国内影视与视频流直连
  - 本地 SQLite（Drift）存储，支持 `.json` 一键备份恢复与自配 WebDAV 双向合并同步（凭据与密钥仅存本机，绝不写入明文备份）

## 高阶配置与构建

<details>
<summary><b>桌面端快捷键</b></summary>

<br />

| 快捷键 | 功能 |
| --- | --- |
| `⌘K` / `Ctrl+K` | 呼出全局搜索与命令面板 |
| `Space` | 播放 / 暂停 |
| `←` / `→` | 快退 / 快进 10 秒 |
| `↑` / `↓` | 增大 / 减小音量 |
| `W` | 切换桌面剧场模式 |
| `F` | 切换全屏 |
| `D` | 开启 / 关闭弹幕 |
| `N` | 播放下一集 |
| `T` / `M` | 切换 2.0x 倍速 / 静音 |
| `Esc` | 关闭抽屉或退出全屏 |

</details>

<details>
<summary><b>自建统一 HTTPS 中转网关（VPS 一键部署）</b></summary>

<br />

若需在无本地代理环境下免梯访问元数据、海外漫画源或 GitHub 应用更新，可使用仓库内置的零依赖 Node.js + Caddy 自动 HTTPS 服务（内置常量时间密钥校验与私网 SSRF 拦截），完整文档见 [deploy/relay-server/README.md](deploy/relay-server/README.md)：

```bash
cd deploy/relay-server
cp .env.example .env    # 填入绑定到 VPS 的域名 RELAY_DOMAIN 与随机密钥 RELAY_TOKEN
docker compose up -d    # Caddy 自动签发并续签免费 HTTPS 证书
```

部署后在「设置 → 网络与解析 → 统一中转 / 代理地址」填入 `https://你的域名` 与密钥，点 **测试连接** 通过即可。

</details>

<details>
<summary><b>本地验证与源码构建</b></summary>

<br />

```bash
flutter pub get
flutter analyze
flutter test
```

各平台 Release 构建（需对应平台工具链）：

```bash
flutter build apk --release --split-per-abi
flutter build macos --release
flutter build windows --release
```

更多工程与架构文档：[docs/DESIGN.md](docs/DESIGN.md) · [docs/UI_DESIGN.md](docs/UI_DESIGN.md) · [AGENTS.md](AGENTS.md)

</details>

## 免责声明与开源协议

- **免责声明**：本软件仅为纯本地多媒体客户端工具，**不内置、不提供、不托管任何第三方内容源或媒体资源**。所有片源与规则均由用户自行导入与管理，请遵守当地法律法规。
- **代码签名**：Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org). 详见 [CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md)。
- **开源协议**：基于 [MIT License](LICENSE) 开源。
