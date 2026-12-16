# GemiNeko App 前端视觉与交互设计规范

> 本文档与 [docs/DESIGN.md](DESIGN.md) 配套，记录最终落地的 **Forui / shadcn 极简骨架 × NipaPlay-Reload 影院沉浸交互 × Apple Liquid Glass 严格双层分离** 双端（Android 移动端 + macOS 桌面端）视觉与交互规范。

---

## 1. 核心设计原则

1. **纯净底布，海报唯一主角**
   - 彻底取消整屏极光、光束、胶片颗粒等装饰性背景层，所有页面统一落于纯净中性画布（曜石深 `#09090B` / OLED 纯黑 `#000000` / 晨雾浅 `#F5F5F7`）；
   - 仅在发现页顶部全出血 Hero 与详情页头图保留由真实封面主色驱动的 **封面动态氛围光**（可关闭，OLED 下强制熄灭）。
2. **严格双层分离：内容层锐利实色，控制层光学玻璃**
   - 列表卡片、海报网格、资源索引吸顶筛选栏、详情区与设置分组卡均为实色中性表面 + `0.55–0.7px` 发丝微边（`10–14px` 同心圆角），绝不滥用全屏模糊；
   - 光学液态玻璃与 Specular Top Rim 顶部高光棱边严格限定于 **4 个悬浮导航与控制层**：移动端悬浮底岛与搜索球、桌面端原生毛玻璃侧栏与居中 `⌘K` 命令面板、播放器与漫画阅读器悬浮 HUD/全屏抽屉、设置页真实玻璃预览卡。
3. **双端一等公民与对称人体工学**
   - **窄屏（`< 840px`）**：精简 `52px` 顶栏（左侧下划线频道切换 + 右上 `48×48` 搜索球，macOS 拖窄窗口时自动左避让红绿灯 `78px`），底部为 4 等分完全对称悬浮液态玻璃底岛（`发现` / `索引` / `收藏` / `设置`），列表下滑自动收拢为紧凑胶囊、上滑或轻点即时弹簧展开；
   - **宽屏（`≥ 840px`）**：macOS 原生无边框透明通顶标题栏（`fullSizeContentView` + 隐藏原生灰条与英文进程名，外观与底色随亮/暗/OLED 实时同步，顶部空白区支持原生拖拽移动与双击缩放），左侧原生半透明毛玻璃侧栏 `GemiDesktopSidebar` 直抵窗口顶边（`216px` 展开 / `80px`（`72px` 全屏）折叠，顶部为红绿灯预留 `36px` 呼吸区，含品牌标识、导航区与全局 `⌘K` 搜索触发器），居中 `cmdk` 命令面板支持 `⌘K` / `Ctrl+K` 唤醒与 `Esc` 恢复原焦点，详情页与沉浸播放/阅读器自动避让红绿灯。
4. **物理弹簧微交互、统一 Forui 体系与零内置源红线**
   - 引入 `forui 0.28.1`（`FTheme` + `FToaster` + `FPopover` + `FSwitch` + `FLucideIcons`），全站清零旧 Material `ChoiceChip` / `FilterChip` / `SwitchListTile`；
   - 使用真实 `SpringSimulation` 弹簧（`fastSpatial` / `defaultSpatial` / `expressiveDetent`）并完整遵循 `GemiNekoMotion.reduced(context)` 减弱动效；
   - 严格保持零内置第三方源与显式可操作报错。

---

## 2. 极简黑白默认主题、四档外观与三档玻璃材质

由 `GemiNekoThemeConfig`（Riverpod 状态，Drift `schemaVersion == 1` 与 v1 JSON/WebDAV 双向兼容）统一驱动，同时生成 1:1 联动的 Material `ThemeData` 与 Forui `FThemeData`：

### 2.1 四档外观模式（`GemiNekoSurfaceMode`）
- **跟随系统（`system`）**：首帧随平台亮暗同步切换 Material 与 Forui 主题及封面氛围光透明度（深 `0.44` / 浅 `0.14`）；v1 对外序列化通过 `followSystemAppearance: true` 扩展字段保持对旧版客户端的完全兼容；
- **曜石深色（`tintedDark`，默认）**：纯净中性画布 `#09090B`、抬升卡片 `#121216`、次级控件 `#1C1C22`、柔白主字 `#F4F4F6` 与次级文字 `#A1A1AA`；
- **OLED 纯黑（`oledBlack`）**：画布、玻璃 HUD 与阅读纯黑基底严格 `#000000`（抬升分组卡与次级控件分别采用 `#0D0D10` / `#16161B` 配合发丝边线以保持层级辨识），强制关闭全部 `BackdropFilter` / `ImageFiltered` 模糊、装饰性渐变（含 Hero 溶入、详情头图、骨架扫光 `ShaderMask`、播放器暗角与双击弧光、漫画中缝阴影）、护盾外发光、换色波纹与 `NoSplash.splashFactory`，跨亮暗或进出 OLED 立即应用零插值帧，彻底杜绝首帧滤镜残留；
- **晨雾浅色（`magazineLight`）**：中性画布 `#F5F5F7`、纯白抬升卡片 `#FFFFFF`（极轻弥散阴影）、次级表面 `#EAECEF` 与深墨排版 `#111318` / `#52525B`。

### 2.2 八套单色克制预设（默认极简黑白）+ 自定义色
| ID | 名称 | 主色 Hex | 定位 |
| --- | --- | --- | --- |
| `mono` | **极简黑白（默认）** | 深 `#F4F4F6` / 浅 `#18181B` | 类似 Apple TV / Linear 的无色偏高对比单色基底 |
| `cyan` | 冰川蓝 | `#38BDF8` | 清透冷静 |
| `crimson` | 银幕红 | `#F43F5E` | 影院重点强调 |
| `violet` | 鸢尾紫 | `#8B5CF6` | 轻奢夜间 |
| `emerald` | 松柏绿 | `#10B981` | 自然护眼 |
| `amber` | 胶片琥 | `#F59E0B` | 暖色胶片（兼漫画随动色） |
| `sakura` | 樱绯粉 | `#EC4899` | 柔和明快 |
| `lime` | 青柠 | `#84CC16` | 高亮活力 |

- 支持 **自定义任意 Hex 主题色**（HSL 三轨滑杆与 6 位 Hex 双向同步；v1 备份中即使携带透明/半透明色值也强制归一化为不透明，并经二分对比度保底算法确保 `readableAccent`、`controlAccent`、`FSwitch` 轨道/滑块、按钮与玻璃透镜在全部表面均满足 WCAG 2.1 **≥ 4.5:1** 普通文本 / **≥ 3.0:1** 非文字控件）；
- 支持可选 **按频道自动切换强调色**（影视银幕红 / 番剧冰川蓝 / 漫画胶片琥）与 **封面动态氛围光**。

### 2.3 三档校准控制层材质（`GemiNekoGlassStyle`）
取消 0–100% 连续滑杆与冗余降透明开关，收敛为三档经过对比度校准的材质（向下映射旧 v1 `(reducedTransparency, glassIntensity)` 字段）：
- **液态通透（`liquid`）**：边缘凸面光学色散着色器 + 8 采样 Vogel 微模糊 + 7 点裁剪自适应对比度 + Specular Top Rim 顶光棱边；
- **轻柔磨砂（`frosted`）**：低饱和度 `BackdropFilter` 磨砂面层 + 轻顶光棱边；
- **实色高对比（`solid`）**：完全禁用滤镜，采用实色高对比抬升表面与发丝边线（OLED 下始终自动生效）。

---

## 3. 核心组件与交互规范

| 组件 | 文件路径 | 核心细节 |
| --- | --- | --- |
| **纯净画布与氛围光** | `lib/shared/widgets/ambient_canvas.dart`<br>`lib/shared/theme/cover_palette.dart` | `GemiAmbientBackground` 输出纯净中性画布并保持子节点树稳定；`CoverAmbientBackdrop` 通过 `ResizeImage(24×24)` 零依赖采样真封面主色，OLED 下严禁绘制渐变 |
| **Forui 底座与设置行** | `lib/shared/widgets/gemi_surfaces.dart` | `GemiSectionCard`（支持文本对齐缩进分隔线）、`GemiFilterPill`（实色背板抗氛围光穿透 + 反色高对比选中态 + 键盘焦点环）、`GemiActionButton`（42px 等高次级操作键含禁用态与无障碍去重语义）、`GemiIconBadge`（28×28 圆角徽章）、`GemiSettingsTile`、`GemiSwitchTile`（集成校准对比度的 Forui `FSwitch`） |
| **Sonner 悬浮轻通知** | `lib/shared/widgets/gemi_toast.dart` | 基于 `FToaster` / `showFToast`，移动端顶部居中避让底岛，桌面端右下角堆叠，无 `FToaster` 独立子树自动回退 |
| **对称底岛与原生侧栏** | `lib/shared/widgets/floating_glass_dock.dart`<br>`lib/app/app_shell.dart` | 窄屏 4 等分光学液态底岛 + 滚动自动收拢胶囊；宽屏原生毛玻璃 `GemiDesktopSidebar` 支持展开/折叠与键盘焦点可达 |
| **形变搜索与 `⌘K` 命令面板** | `lib/shared/widgets/morphing_top_search.dart` | 窄屏右上玻璃球原地展开；桌面端居中 `cmdk` 命令面板，支持 `⌘K`/`Ctrl+K`、影视 / 番剧 / 漫画三档检索（影视排除 Kazumi 与动漫命中，番剧聚合 Kazumi 与动漫命中）、最近 10 条历史、三类本地源按域对称直达 `/browse` 与 `Esc` 恢复原焦点 |
| **影院海报与续播体系** | `lib/shared/widgets/catalog.dart` | `MediaPosterCard` 统一 `10px` 圆角、`0.6px` 内镜面边框、仅缩放海报画面（标题固定）、高对比评分丸子；`ResumeTile` 历史续看行带三类媒体发丝微标与永不截断进度数字 |
| **沉浸详情共享组件** | `lib/shared/widgets/detail_components.dart` | `DetailImmersiveBackdrop` 全页铺满海报沉浸舞台（横版剧照清澈铺满、竖版海报柔焦铺满、5 段纵向影院光幕 + 轻视差 + 滚动护眼薄纱；OLED 严格零模糊零渐变改用实色纯黑遮罩）、`DetailImmersiveSection` 轻透承托面、`DetailBackdropSliverAppBar` 通透呼吸开篇与折叠实色顶栏、`DetailPoster` 10px 圆角、`DetailRangeChunkBar` 50 集/话虚拟分段 |
| **NipaPlay 沉浸播放与阅读** | `lib/features/player/*`<br>`lib/features/manga/manga_reader_page.dart` | `14–16px` 扁平纯柔光磨砂顶/底 HUD 与 Specular Rim（禁用液态折射避免反射字幕、全屏按钮统一置于底部右下角、精简细轨音量条与无冗余侧栏）、macOS 原生全屏空间双向同步、Android/iOS 重力感应自动横屏全屏与 `shortEdges` 挖孔延伸、全屏右侧磨砂选集/换源抽屉、10px 剧集网格、Lucide 图标、平直细轨进度条、双击累加反馈（OLED 改实色胶囊）、Canvas 弹幕与 Anime4K 超清抽屉；漫画支持四阅读模式、双页中缝（OLED 实色黑线）、三档阅读底色与高对比章末过渡卡 |

---

## 4. 页面与双端自适应结构

使用 `GoRouter` 的 `StatefulShellRoute.indexedStack` 保活 4 个一级页面状态：

| 路由 | 一级 Tab / 路由 | 移动端（`< 840px`） | 桌面端（`≥ 840px`） |
| --- | --- | --- | --- |
| `/discover` | 发现 | 影视支持 **豆瓣国内直连片库**（未配 TMDB 或手机不开梯子时默认展示，免 Key 浏览电影/剧集与标签分页、封面自动带防盗链 Referer）与 **TMDB 全出血 Hero + 影片库**（已配 Key 时支持一键切换或异常回退豆瓣直连）、`FPopover` 题材筛选浮层（`rootOverlay` + `Esc` 恢复焦点）；番剧无框周历（Bangumi 封面自动升级 HTTPS 并支持代理同主机升级）+ Bangumi 番剧片库（三档榜单/题材与无限加载）；漫画精选横条与多源分页无限热门墙（发现页不混入片源最近更新，单源浏览归口索引页） | 左侧通顶 `GemiDesktopSidebar` + 宽屏沉浸 Hero 悬停翻页控制 + 自适应多列海报墙 |
| `/browse` | 索引 | 顶部「影视 / 番剧 / 漫画」三域胶囊切换（自动适配当前频道与可用源）；影视域展示 MacCMS 源并剔除动漫分类，番剧域聚合 Kazumi 规则源与 MacCMS 动漫分类，漫画域展示单源分页排行榜（显式占位符或存量 query/path 自动翻页）与纯搜索引导；实色 `gemi.canvas` 吸顶筛选栏 + shadcn 选源器（按测活延迟排序搜索） | 同左，网格列数随窗口宽度自适应 |
| `/shelf` | 收藏 | 稳定常驻「全部 / 影视 / 番剧 / 漫画」跨分段保持的媒体筛选（带分段实时计数，会话内切换状态分段不重置）；动态分段标签（全部/影视/番剧为在追/看完，漫画自动切为在读/读完）与动态菜单动作；收藏三列 `10px` 海报墙带高对比进度条，历史行带三类发丝媒体微标且支持左滑删除，离线缓存按影视/番剧精准过滤，漫画筛选给出清晰规划提示与一键切回 | 收藏海报墙按内容宽度自适应 4–6 列，历史与离线支持双列 |
| `/settings` | 设置 | 单列 `GemiSectionCard` 分组、`28×28` Lucide 图标徽章、`GemiSettingsTile`（含「规则仓库」商店、TMDB Key、可选自建 TMDB / Bangumi 镜像反代地址、`.json` 配置文件导入/导出）与 `FSwitch` 开关行、真实顶光玻璃预览与 HSL 取色器 | 内容区 `≥ 1040px` 启用 1180px 居中双栏（共用单条 `Scrollable` 轴，零嵌套滚动），窄于 `1040px` 自动单列 760px |
| `/repositories` | 规则仓库 | 零内置源空态引导、顶部横向仓库切换胶囊、关键词搜索与协议/可更新/未安装筛选、单条按需安装/更新/重装、批量更新进度条与刷新失败保留旧表报错条；「导入订阅」粘贴远程链接自动引导跳转并预填 | macOS 通顶可拖拽顶栏 + 红绿灯 `78px` 避让、左侧 `276px` 仓库管理栏（含可更新计数角标与代理/编辑菜单）+ 右侧规则商店视图 |
| `/detail/:sourceKey/:vodId`<br>`/manga/detail/:sourceKey/:mangaId` | 详情页 | `Hero` 封面飞入 + 全页海报沉浸舞台与轻透简介承托 + 统一 `SquishPlayButton` / `42px` `GemiActionButton` 动作栏 + `10px` 选集/章节网格与 `2.5px` 底部实绘进度丝线 + 异步离屉仍可达的离线缓存吐司 | 全页沉浸海报舞台 + `940px` 居中排版与通透折叠顶栏 |
| `/player` | 视频播放 | `14–16px` NipaPlay 风格悬浮磨砂 HUD（右下角全屏键）、挖孔铺满真全屏、手机横握自动进横屏全屏 / 竖握自动退回、左右双击 ±10s 累加、左亮右音与长按 2x 涡轮倍速、锁屏防误触、精简单行状态栏与按需展示片源/线路 | 8:4 影院双栏、精简无冗余控制栏、macOS 原生全屏空间双向同步、全屏右侧玻璃选集/切线/换源抽屉、播放隐针与移动唤醒、完整键盘快捷键 |
| `/manga/read` | 漫画阅读 | 沉浸系统栏与底角微状态角标、条漫 2.0x / 翻页 2.2x 双击缩放、日漫 RTL 镜像翻页、高对比章末过渡卡与无框 `GemiFilterPill` 模式抽屉 | 滚轮与方向键翻页、双页拼接中缝阴影、三档阅读底色与 `Ctrl`/`⌘` 缩放快捷键 |

---

## 5. 开源参考吸收记录

- **Forui（MIT）与 shadcn/ui**：极简中性四阶表面阶梯、发丝微边、无框反色高对比筛选胶囊、原生 `FTheme` / `FPopover` / `FSwitch` / `FToaster` / `FLucideIcons`；
- **AimesSoft/NipaPlay-Reload**：扁平磨砂播放器顶/底 HUD、右侧全屏毛玻璃选集与换源抽屉、沉浸视频舞台层次；
- **Apple TV / Infuse / Fladder**：发现页 `y = 0` 全出血 Hero、10px 内高光海报卡片（仅缩放画面）、封面主色动态氛围光；
- **Kazumi / Animeko / PiliPlus**：`media_kit` 弹幕/Anime4K 工具栏、无感换源与延迟排序、移动端亮音/倍速/锁屏手势；
- **Glasswork（MIT，Copyright (c) 2026 Kubai087）与 Apple Liquid Glass 光学规范**：`shaders/liquid_glass.frag` 区域化边缘色散、8 采样 Vogel 螺旋模糊、7 点梅花裁剪自适应对比度、Specular Top Rim 矢量高光棱边及恒定 Element 树层级。
