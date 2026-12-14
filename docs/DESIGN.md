# GemiNeko App 架构与设计文档

> **定位**：基于 Flutter 的 **Android + macOS** 纯本地多媒体客户端。**零内置源、不依赖自建后端**，由用户自行导入外部片源/规则源，并支持可选元数据增强（Bangumi / 自填 TMDB Key / 豆瓣）与跨端备份同步。

---

## 1. 产品定位与边界

### 1.1 核心约束（不可违反）
- **零内置内容源**：安装包、默认配置与测试夹具不得包含任何第三方真实资源站域名、MacCMS 网址、订阅链接或模型/TMDB Key。
- **纯本地运行**：应用不强制连接任何自建服务器；片源配置、收藏、观看进度、历史记录与元数据缓存全部持久化在本地 SQLite（Drift）。
- **双端统一体验**：单代码库支持 **Android（手机/平板）** 与 **macOS（桌面窗口）**，延续 GemiNeko 明暗双主题与三频道强调色（番剧青蓝 `#00A8E8`、影视暖红 `#E11D48`、漫画玫红 `#F43F5E`）。

### 1.2 复用来源记录
核心协议与算法参考并移植自兄弟仓库 `mangashelf`（基线提交 `0b72234`）：
- `web/src/lib/hlsAdFilter.ts` → `lib/core/hls/hls_ad_filter.dart`（1:1 移植 HLS 清洗规则，补充子清单分片相对路径绝对化重写以适配本地微代理）
- `server/.../cinema/Base58Codec.java` → `lib/protocols/maccms/base58_codec.dart`
- `server/.../cinema/CinemaSourceService.java` → `lib/protocols/maccms/subscription_parser.dart`（兼容 MoonTV `api_site` / TVBox `sites[]` / LibreTV `apis[]` / Base58）
- `server/.../cinema/MacCmsClient.java` + `CinemaAggregationService.java` → `lib/protocols/maccms/maccms_client.dart` 与 `cinema_aggregator.dart`（沿用线路解析、两跳重定向、2 MiB 响应上限和匹配评分。客户端直接访问用户导入的 HTTP(S) 地址，以有限并发、逐源超时与可取消的 Dart Stream 替代服务端线程池和 SSE，允许本地网络片源）
- `web/src/pages/Cinema.tsx` → 多源最近更新仅保留电影/电视剧与按片名去重规则

---

## 2. 技术栈选型

| 层级 | 选型 | 说明 |
| --- | --- | --- |
| 框架 | **Flutter 3.x**（Dart 3） | Android + macOS 单代码库，自适应响应式布局 |
| 状态管理 | **Riverpod (`flutter_riverpod`)** | 无 BuildContext 耦合、支持 Stream 并发搜源与依赖注入 |
| 路由 | **GoRouter** | 声明式路由、深度链接、窄屏/宽屏壳无缝切换 |
| 网络层 | **Dio** | 支持超时控制、取消令牌、**元数据/视频代理分流** |
| 本地存储 | **Drift (SQLite)** | 强类型显式 SQL + Schema 迁移（`sources` / `favorites` / `watch_progress` / `meta_cache`） |
| 媒体播放 | **`media_kit` + `media_kit_video` (libmpv)** | Android MediaCodec / macOS VideoToolbox 硬解、HLS/MP4/MKV、原生支持 Anime4K GLSL 超清 |
| 去广告 | **进程内 `127.0.0.1` Dart `HttpServer`** | 仅拦截清洗 `.m3u8` 文本，媒体分片由播放器 100% 直连 CDN |

---

## 3. 核心架构设计

### 3.1 客户端 HLS `.m3u8` 去广告（双端一致，零中转流量）
为避开 iOS/Android/macOS 原生播放器各自封闭的 HLS 加载器差异，应用进程内启动一个仅绑定 `127.0.0.1` 随机端口的轻量 HTTP 服务：
1. 播放器请求 `http://127.0.0.1:<port>/playlist.m3u8?url=<encoded>&token=<sessionToken>`（`token` 仅内存随机生成，防本机其他进程滥用）；
2. 本地微代理使用设备自身直连网络拉取上游 `.m3u8` 文本；
3. 执行 `cleanHlsPlaylist`：
   - Master Playlist 原样透传（仅将子清单 URI 改写为本地微代理路径，供 `media_kit` 选码率后二次清洗）；
   - Media Playlist 剔除 SCTE-35 `CUE-OUT..CUE-IN`、显式广告路径以及主内容 >50% 时的 ≤90s 异源 `#EXT-X-DISCONTINUITY` 块；
   - 触发 >40% 时长或剩余 0 分片时触发防误删护栏，原样透传；
   - 遵循 **RFC 8216 §5.2**：剔除分片导致 `outSeq != origSeq` 且存在无显式 `IV=` 的 `AES-128`/`SAMPLE-AES` 密钥时，自动补齐原始序列号 128-bit `IV=0x...`；
   - 将保留的分片 URI（`.ts`/`.m4s`）和密钥/初始化段 URI 重写为**原始上游绝对 URL**，由 libmpv 直接从 CDN 下载播放；
4. 代理启动失败或首帧前加载失败时，提示用户并自动直连一次。出首帧后发生错误，由用户选择恢复操作。

### 3.2 代理分流策略
设置页允许用户可选配置 HTTP 代理，且默认采用**分流策略**：
- **元数据请求**（TMDB / Bangumi / 可选豆瓣）：若用户开启代理则走代理；
- **片源播放流与图片 CDN**：默认直连设备本地网络（避免国内 CDN 走海外代理触发 `403 region denied`），允许用户按需覆盖。

### 3.3 自适应双端 UI 骨架
- **窄屏（`< 840px`，Android 手机）**：
  - 底部 4 Tab：`发现` / `索引` / `收藏与历史` / `我的与片源`；
  - 播放页支持全屏手势（左亮度 / 右音量 / 滑动快进 / 长按倍速）、防误触锁屏与画中画 PiP。
- **宽屏（`≥ 840px`，macOS 桌面 / 平板横屏）**：
  - 左侧可折叠 `NavigationRail` + 顶部搜索栏；
  - 播放页采用 8:4 影院双栏（左播放器 + 右选集与流式多源切换），支持 `Space / ←→ / ↑↓ / F / M / T` 快捷键。
- **macOS 沙盒权限**：
  - `DebugProfile.entitlements` 与 `Release.entitlements` 必须同时声明 `com.apple.security.network.client` 与 `com.apple.security.network.server`（用于本地 `127.0.0.1` 去广告微代理监听）。

### 3.4 本地存储与无服务器跨端同步
本地 SQLite（Drift）核心表：
- `sources`：`id`, `source_key`, `name`, `protocol` (`maccms` / `kazumi`), `api_url`, `detail_url`, `rules_json`, `is_adult`, `enabled`, `priority`, `last_status`, `last_latency_ms`, `updated_at`
- `favorites`：`id`, `channel` (`cinema` / `anime`), `item_key`, `title`, `cover_url`, `status` (`WATCHING` / `COMPLETED`), `meta_json`, `updated_at`
- `watch_progress`：`item_key` (PK), `source_key`, `vod_id`, `title`, `cover_url`, `line_index`, `episode_ordinal`, `episode_label`, `position_ms`, `duration_ms`, `updated_at`
- `meta_cache`：`cache_key` (PK), `payload_json`, `expires_at`, `stale_until`（支持 `stale-if-error` 兜底）

跨设备同步（Android ↔ macOS）：支持 **JSON 配置文件一键导入/导出**，并在阶段 2 支持用户自填 **WebDAV**（坚果云 / NAS / Alist）双向按 `updated_at` 合并。

---

## 4. 里程碑规划

| 阶段 | 范围 | 验收标准 |
| --- | --- | --- |
| **M0 工程基座** | Flutter Android+macOS 工程骨架、双端网络权限、主题与自适应导航壳、纯 Dart HLS 去广告清洗器 + 本地微代理 + 多格式订阅解析器与单测 | `flutter analyze` 零警告、`flutter test` 全通过 |
| **M1 影视与 MacCMS 番剧闭环（当前）** | Drift SQLite 落库、片源导入/测活、MacCMS 多源流式搜索、发现/索引/详情页、`media_kit` 播放器 + 去广告实播 + 本地收藏与续播 | 导入外部 `config.json` 后可搜片、选源、去广告流畅播放并续播 |
| **M2 番剧增强与双端同步** | Bangumi 新番时刻表、可选 TMDB/豆瓣元数据、Canvas 弹幕层、Anime4K GLSL 超清、Kazumi 规则源导入、JSON & WebDAV 同步 | Android 与 macOS 可通过 WebDAV 同步片源与播放进度 |
| **M3 离线缓存与漫画扩展** | 剧集沙盒离线下载；声明式 JSON 漫画源导入与条漫/双页/RTL 阅读器 | 按需推进 |

### M1-A 本地数据与播放预览

- 首帧显示加载状态，读取 Drift 后开放编辑。设置、片源、收藏与进度按操作顺序写入，收藏和历史以片源标识与作品编号联合区分。
- 片架和设置共用 JSON 备份入口。导出包含完整片源地址和代理配置，不含元数据缓存。导入会在校验后以事务覆盖本地偏好、片源、收藏和历史，请仅使用可信备份并妥善保管剪贴板内容。
- 详情页和续播会重新请求播放线路，历史只保存线路索引、集数和位置。无剧集参数的交互预览使用模拟时间轴，不访问片源、不写入历史。

### M1-B 实播、清单代理与续播

- 应用入口初始化 `media_kit`，原生解码器配置最小网络协议白名单（`tcp/tls/http/https/crypto`），阻断 `file/data/udp/rtp` 等非预期协议。详情页传入线路、集序、历史位置与已启用的同片候选源。每次打开由 Riverpod 工厂创建独立解码器，默认以暂停态打开并在注入最新音量与倍速后复核播放意图；重载和离开页面时通过串行释放链依次完成取消订阅、停止播放与释放解码器后再创建新会话。切源详情请求可取消。
- `PlaybackUrlResolver` 只允许 HTTP(S) 媒体。MP4 直连，网页线路显示换线和切源入口。HLS 开启护盾时懒启动回环代理，以内存随机 128-bit 不透明路径（`/p/<id>.m3u8`）映射上游地址与单次 `requestId`，避免将完整上游 URL 与查询密钥写入 `media_kit` 的临时播放列表文件（注：`media_kit` 原生打开网络流时仍会在临时目录短暂写入该回环路径并约 5 秒后删除）。手动直连与自动回退均保留全局护盾偏好；切换护盾时基于已记录的移除广告时间区间自动换算清洗/原流时间轴位置。
- 代理只处理清单，默认上限 2 MiB，单次拉取总超时 8 秒，禁用自动重定向并手动限制最多 5 跳相对/绝对 HTTP(S) 跳转（遇到 3xx 立即关闭连接不读取大响应体）。未知或过期标识返回 403，非法地址返回 400，超限返回 413，安全策略拦截（清单或跳转含非 HTTP(S) 引用）返回 422 并发出拦截事件（播放器禁止自动回退直连），上游异常或非清单返回 502，超时返回 504。混合块内按分片识别显式广告，保留 40% 时长护栏、隐式 IV 修复与移除区间记录；统计按 `requestId` 精准隔离，不串集、不串旧重载。
- 区分原生视频输出就绪与真实播放确认：收到首帧后结合有效播放进度/缓冲或暂停就绪态再确认成功，未确认前提前 `completed` 视为异常进入恢复流程，绝不误跳下一集或清空原片源回滚信息。等待 20 秒仍未确认播放视为超时。错误提示仅展示脱敏分类和可识别的 HTTP 状态码。
- 时长未知时记为零，收到正时长后使用解码器数值。高频进度只更新局部控件，每 5 秒检查一次变化，暂停、定位、切换、后台和退出时立即保存。已确认播放后自然结束单次触发下一集连播。片头时长沿用 Drift 播放偏好与 JSON 备份字段 `skipIntroSeconds`（缺省兼容 90 秒，合法范围 `0–600` 秒），选择 0 秒关闭提示，其他档位需点按才跳转。
- 舞台单击切换控制栏，双击播放或暂停，长按临时使用 2 倍速，横滑松手定位，左侧上下滑调节舞台遮罩，右侧上下滑调节播放器音量。锁屏通过 `ExcludeFocus + IgnorePointer` 同时禁用触控与焦点激活，文本输入聚焦时跳过播放器快捷键。宽屏按 F 隐藏或恢复选集面板，Esc 优先退出剧场，其次离开播放页。空格切换播放状态，左右键移动 10 秒，上下键调节 10% 音量，M 静音，T 切换 2 倍速。

#### 验证边界

- 本地 HTTP 测试使用回环服务器验证代理改写、统计、护栏、IV 与错误响应。Widget 测试注入可控播放引擎，配合真实内存 SQLite 验证重载、恢复、切源、连播、进度和交互。
- macOS 调试构建使用临时生成的本地 HLS 样片验证原生首帧、清洗、两集连播和进度写入。另一次验证让第一集代理上游返回 503，确认播放器自动直连，下一集仍使用清洗代理。样片与验证入口不随应用分发。未使用外部片源，未验证 Android 真机、不同设备的硬解兼容性或第三方服务的鉴权行为。
