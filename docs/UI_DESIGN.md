# GemiNeko App 前端视觉与交互设计规范

> 本文档与 [docs/DESIGN.md](DESIGN.md) 配套，定义 **移动端优先（Mobile-First）**、兼顾 **macOS 宽屏自适应** 的前端视觉系统、多主题情绪色、特色动效与页面信息架构。

---

## 1. 设计原则

1. **原生 App 手感优先，告别网页模板感**
   - 摒弃传统顶部实心导航条与重复套娃灰框；手机端采用全出血环境光画布、悬浮液态玻璃底岛与阻尼底部抽屉。
2. **对称、单手拇指工学与滚动收拢**
   - 窄屏（`< 840px`）底栏为 **4 等分完全对称悬浮液态玻璃岛**：`发现` / `片库` / `片架` / `设置`；
   - 遵循 iOS 26 Liquid Glass 交互规范，窄屏列表向下滚动时底岛平滑收拢为紧凑玻璃胶囊（显示当前页图标与名称），向上滚动或轻点胶囊即时弹簧展开；
   - 搜索入口置于顶部右上角（桌面端支持 `⌘K` / `Ctrl+K` 快捷键），点击后原地向左平滑形变展开为影视/漫画统一搜片条，避免底栏失衡；
   - 详情页与播放/阅读页作为二级路由，播放/阅读全屏沉浸态自动隐藏系统栏与底栏。
3. **Material 3 Expressive 物理动效与触感反馈**
   - 使用真实 `SpringSimulation` 物理弹簧取代线性补间，配合轻量 `HapticFeedback` 与无障碍 `GemiNekoMotion.reduced(context)` 自动降级：
     - **快速空间弹簧（`fastSpatial`，按钮按压回弹 / 微开关）**：`stiffness: 800, dampingRatio: 0.68`
     - **标准空间弹簧（`defaultSpatial`，底栏滑块速度继承回弹 / 搜索展开）**：`stiffness: 380, dampingRatio: 0.80`
     - **紧凑止动弹簧（`expressiveDetent`，底岛收拢展开 / 面板切换）**：`stiffness: 520, dampingRatio: 0.76`
4. **严格遵守零内置源与显式报错**
   - 冷启动默认无任何内置片源，通过零源引导与弹簧底部抽屉引导用户粘贴或导入外部订阅配置；
   - 所有网络/解析/播放异常均提供清晰原因与单步恢复操作（换线 / 换源 / 直连重试）。

---

## 2. 多主题情绪色彩体系

色彩架构分为三层，由 `GemiNekoThemeConfig`（Riverpod 状态）统一驱动，并通过 `ThemeExtension<GemiNekoSemanticColors>` 实现平滑 `lerp` 过渡：

### 2.1 三种画布基底（`GemiNekoSurfaceMode`）
- **染色暗黑（默认）**：向深色画布注入约 `3%` 当前主题色相微染，避免千篇一律的死灰底，切换不同主题色时整屏情绪氛围随之改变；
- **OLED 纯黑**：画布严格 `#000000`，面向 Android OLED 夜间观影省电与黑边融合（跨端同步时建议仅本机生效）；
- **杂志浅色**：低眩光微暖纸感底布 + 高对比墨黑排版。

### 2.2 八套内置情绪主题色 + 自定义色
| ID | 名称 | 主色 Hex | 染色暗黑底 | 环境氛围光 |
| --- | --- | --- | --- | --- |
| `cyan` | 海盐青（默认） | `#00B4F0` | `#09111A` | `#0D3B54` |
| `crimson` | 银幕红 | `#F43F5E` | `#160B0F` | `#4C1121` |
| `violet` | 极光紫 | `#9B7BFF` | `#100C1A` | `#321B5C` |
| `emerald` | 森雾绿 | `#10D492` | `#081410` | `#0B4232` |
| `amber` | 胶片琥 | `#F5A623` | `#151008` | `#4D2F09` |
| `sakura` | 樱桃粉 | `#FB6F92` | `#170D12` | `#4F1830` |
| `lime` | 赛博柠 | `#B4F02E` | `#0E1309` | `#2D400C` |
| `mono` | 极简银 | `#94A3B8` | `#0D0E11` | `#262B36` |

- 支持 **自定义任意 Hex 主题色**（通过 `ColorScheme.fromSeed` 与 WCAG 对比度实时计算自动保证按钮文字、聚焦描边与护盾图标在明暗三基底下均 ≥ 4.5:1）；
- 支持可选 **按频道自动切换强调色**（影视暖红 / 番剧青蓝）与 **封面动态氛围光**；
- 切换主题色时从点击坐标 `(dx, dy)` 向外扩散 **全屏圆形色波（径向波纹过渡）**。

---

## 3. 核心特色组件与交互规范

| 组件 | 文件路径 | 核心交互细节 |
| --- | --- | --- |
| **语义表面与统一骨架** | `lib/shared/widgets/gemi_surfaces.dart`<br>`lib/shared/widgets/shimmer_skeleton.dart` | `GemiSectionCard` 分组圆角表面、`GemiInteractiveSurface` 按压微缩与桌面悬停、`GemiMediaBadge` 统一角标；单控制器 Shimmer 骨架屏覆盖海报网格、详情、周历与搜索列表 |
| **真封面主色氛围光** | `lib/shared/theme/cover_palette.dart` | 零依赖 `ResizeImage(24×24)` + RGBA 主色采样，偏向高饱和影视/漫画主色并忽略黑边；OLED 纯黑模式下严格不绘制渐变 |
| **圆形波纹换肤容器** | `lib/shared/widgets/theme_wave_overlay.dart` | 监听主题变更触发点坐标，播放全屏径向色波扩散与渐隐动画 |
| **对称悬浮液态底岛** | `lib/shared/widgets/floating_glass_dock.dart` | 4 Tab 等分光学液态玻璃胶囊（边缘凸面 RGB 色散 + 8 采样 Vogel 模糊 + 7 点裁剪自适应对比度 + 双层矢量镜面高光棱边），内嵌透明水晶透镜支持速度继承 `SpringSimulation` 拖拽；窄屏下滑自动收拢为紧凑胶囊 |
| **顶部统一形变搜索栏** | `lib/shared/widgets/morphing_top_search.dart` | 右上按钮（及桌面 `⌘K`/`Ctrl+K`）原地展开为全站影视/番剧/漫画统一搜索条，自动跟随当前频道并可切换搜索域，展示带海报缩略图的聚合结果卡 |
| **果冻形变主按钮** | `lib/shared/widgets/expressive_buttons.dart` | `SquishPlayButton` 压缩形变后由 `fastSpatial` 物理弹簧回弹；`MorphIconButton` 收藏态圆→方圆弹跳 |
| **沉浸详情共享组件** | `lib/shared/widgets/detail_components.dart` | 固定返回 `SliverAppBar` + 全出血 Backdrop 头图、超过 3 行自动可折叠简介、50 集/话区间分段虚拟网格 |
| **M3E 呼吸波浪进度条** | `lib/shared/widgets/wavy_progress_bar.dart` | `CustomPainter` 绘制正弦波形已播轨迹与半透明缓冲轨，支持矮屏紧凑模式、`H:mm:ss` 等宽计时与拖动时间气泡 |
| **HLS 去广告护盾微开关** | `lib/shared/widgets/ad_shield_switch.dart` | 物理旋钮式胶囊开关，直观展示本地 `127.0.0.1` 清单清洗状态与一键回退直连 |
| **零源导入弹簧抽屉** | `lib/shared/widgets/source_import_sheet.dart` | 底部弹性抽屉，支持剪贴板一键读取、MoonTV/TVBox/LibreTV/Kazumi/声明式漫画规则实时解析与显式报错 |

---

## 4. 路由与双端自适应结构

使用 `GoRouter` 的 `StatefulShellRoute.indexedStack` 保活 4 个一级页面状态：

| 路由 | 一级 Tab / 路由 | 移动端（`< 840px`） | 桌面端（`≥ 840px`） |
| --- | --- | --- | --- |
| `/discover` | 发现 | 顶透明浮栏 + 影视 TMDB Hero 画报横幅 / 番剧横滑周历 / 漫画 Sliver 热门墙 + 下拉刷新 | 左侧半透明圆角 `NavigationRail` + 宽幅画报发现页 |
| `/browse` | 片库 | 默认直选首个可用源、多源单行横滑筛选 + 懒加载 Sliver 海报网格 | 同左，列数随窗口宽度自适应 |
| `/shelf` | 片架 | 在看 / 已看 / 历史 / 离线四段平滑切换 + 清空确认 + 分组备份卡 | 宽屏收藏自动切为多列海报墙（`maxWidth: 1120`） |
| `/settings` | 设置 | 分组 `GemiSectionCard`（主题微缩预览 + HSL/Hex 可视化取色器 + 多源独立管理抽屉 + 代理/弹幕/同步） | 同左，限宽居中排布，去除移动端底岛假留白 |
| `/detail/:sourceKey/:vodId`<br>`/manga/detail/:sourceKey/:mangaId` | 详情页 | `Hero` 封面飞入 + `SliverAppBar` 吸顶返回与全出血头图 + 真封面氛围光 + 50 集/话虚拟网格 | 边缘到边缘全宽头图 + `940px` 居中排版 |
| `/player` | 视频播放 | 平滑进退 HUD、矮屏瘦身、左右双击 ±10s、自适应横滑/亮音可视化胶囊、剧场真全屏隐藏系统栏 | 8:4 影院双栏（左播放器 + 右选集/换源）+ 桌面快捷键 |
| `/manga/read` | 漫画阅读 | 沉浸系统栏 + 底角微状态角标、双击 2.2x 缩放、日漫 RTL 镜像翻页与章末过渡卡 | 键鼠滚轮/方向键翻页、双页中缝无缝拼接 |

---

## 5. 开源参考吸收记录

- **Fladder**：详情与发现页氛围光取色、去框化画报质感与宽屏呼吸感；
- **Kazumi**：`media_kit` 播放工具栏结构、弹幕与超清扩展位；
- **Animeko**：无感换源保进度与延迟徽标设计；
- **PiliPlus**：移动端播放手势（左亮右音、长按倍速、锁屏防误触）；
- **Material 3 Expressive**：弹簧物理动效、形状形变按钮与波浪播放进度条；
- **Glasswork（MIT，Copyright (c) 2026 Kubai087）与 MarcoMovie / iOS 26 Liquid Glass 光学设计原则**：`shaders/liquid_glass.frag` 采用区域化边缘色散（仅在凸面倒角 `curve > 0.015` 启用 RGB 三通道色散，平坦中心合并单采）、8 采样 Vogel 螺旋微模糊与 7 点梅花裁剪自适应对比度采样，配合矢量双层发丝镜面高光棱边（`SpecularRimPainter`）、中性双层物理投影、色彩鲜活模糊回退（`ImageFilter.compose`）及恒定子节点 `Element` 树层级（避免异步着色器加载或透明切换时丢失输入状态）。
