/// 详情页（影视 / 番剧 / 漫画）共享沉浸头图 SliverAppBar、可折叠简介与 50 集/话分段导航。
library;

import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../theme/cover_palette.dart';
import 'catalog.dart';
import 'gemi_surfaces.dart';
import 'macos_window_chrome.dart';

/// 每段默认展示的剧集/章节数。
const int kDetailRangeChunkSize = 50;

/// 计算给定 0-based 位置所属的分段索引。
int detailRangeChunkForIndex(
  int itemIndex, {
  int chunkSize = kDetailRangeChunkSize,
}) {
  if (itemIndex <= 0 || chunkSize <= 0) return 0;
  return itemIndex ~/ chunkSize;
}

/// 计算指定分段的 `[start, end)` 切片边界（均为 0-based）。
(int start, int end) detailRangeBounds(
  int chunkIndex,
  int totalCount, {
  int chunkSize = kDetailRangeChunkSize,
}) {
  if (totalCount <= 0 || chunkSize <= 0) return (0, 0);
  final int maxChunk = (totalCount - 1) ~/ chunkSize;
  final int safeChunk = chunkIndex.clamp(0, maxChunk);
  final int start = safeChunk * chunkSize;
  final int end = (start + chunkSize).clamp(0, totalCount);
  return (start, end);
}

class DetailPoster extends StatelessWidget {
  const DetailPoster({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final Color? ambient = context.gemiColors.isOled
        ? null
        : CoverAmbientScope.colorOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          if (ambient != null)
            BoxShadow(
              color: ambient.withValues(alpha: .30),
              blurRadius: 28,
              offset: const Offset(0, 8),
            ),
          BoxShadow(
            color: Colors.black.withValues(alpha: .28),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// 详情页全页海报沉浸背景舞台（影视 / 番剧 / 漫画共享）。
///
/// - 海报铺满整页视口，支持微妙滚动视差与下拉微幅呼吸放大；
/// - 非 OLED 模式：横版剧照清晰铺满、竖版海报柔焦铺满，叠 5 段影院级纵向光幕与随滚动渐深的护眼薄纱；
/// - OLED 纯黑模式：严格零 `ImageFiltered`、零 `BackdropFilter`、零渐变，仅用清晰海报 + 实色半透纯黑遮罩。
class DetailImmersiveBackdrop extends StatelessWidget {
  const DetailImmersiveBackdrop({
    super.key,
    required this.child,
    this.backdropUrl = '',
    this.isLandscapeBackdrop = false,
    this.scrollOffset,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final Widget child;
  final String backdropUrl;
  final bool isLandscapeBackdrop;
  final ValueListenable<double>? scrollOffset;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final String cleanUrl = MacCmsClient.sanitizeHttpUrl(backdropUrl);
    if (cleanUrl.isEmpty) return child;

    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool reduced = GemiNekoMotion.reduced(context);

    Widget rawCover = Cover(
      cleanUrl,
      radius: 0,
      aspectRatio: null,
      alignment: const Alignment(0, -0.35),
      cacheWidth: 960,
      innerBorder: false,
      dio: dio,
      proxyKey: proxyKey,
      headers: headers,
    );
    if (!isLandscapeBackdrop && !gemi.isOled) {
      rawCover = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 11, sigmaY: 11),
        child: Transform.scale(scale: 1.08, child: rawCover),
      );
    }

    Widget buildLayer(double offset, Widget coverLayer) {
      final double parallaxY = reduced
          ? 0.0
          : -(offset.clamp(0.0, 640.0) * 0.08);
      final double stretchScale = reduced
          ? 1.04
          : offset < 0
          ? 1.04 + ((-offset) / 640.0).clamp(0.0, 0.14)
          : 1.04;
      final double scrollDepthT = (offset / 360.0).clamp(0.0, 1.0);

      return Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            key: const ValueKey<String>('detail-immersive-backdrop'),
            child: Transform.translate(
              offset: Offset(0, parallaxY),
              child: Transform.scale(
                scale: stretchScale,
                alignment: Alignment.topCenter,
                child: coverLayer,
              ),
            ),
          ),
          if (!gemi.isOled) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    gemi.canvas.withValues(alpha: isDark ? 0.12 : 0.14),
                    gemi.canvas.withValues(alpha: isDark ? 0.36 : 0.46),
                    gemi.canvas.withValues(alpha: isDark ? 0.68 : 0.78),
                    gemi.canvas.withValues(alpha: isDark ? 0.80 : 0.88),
                    gemi.canvas.withValues(alpha: isDark ? 0.88 : 0.93),
                  ],
                  stops: const <double>[0.0, 0.24, 0.50, 0.76, 1.0],
                ),
              ),
            ),
            if (scrollDepthT > 0.01)
              ColoredBox(
                color: gemi.canvas.withValues(
                  alpha: scrollDepthT * (isDark ? 0.12 : 0.08),
                ),
              ),
          ] else
            ColoredBox(
              color: Colors.black.withValues(
                alpha: 0.74 + scrollDepthT * 0.18,
              ),
            ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: scrollOffset == null
                ? buildLayer(0.0, rawCover)
                : ValueListenableBuilder<double>(
                    valueListenable: scrollOffset!,
                    child: rawCover,
                    builder: (_, double offset, Widget? coverLayer) =>
                        buildLayer(offset, coverLayer!),
                  ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 沉浸详情页轻透承托面板（保证全页海报之上简介、选集等文本始终具备高对比可读性）。
class DetailImmersiveSection extends StatelessWidget {
  const DetailImmersiveSection({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color fill = gemi.isOled
        ? gemi.elevatedSurface
        : gemi.elevatedSurface.withValues(alpha: isDark ? 0.60 : 0.80);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gemi.glassBorder, width: 0.6),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 沉浸详情页固定顶栏 + 全出血 Backdrop 头图（滚动收起时自动显现片名与实色背板）。
class DetailBackdropSliverAppBar extends ConsumerWidget {
  const DetailBackdropSliverAppBar({
    super.key,
    required this.title,
    required this.onBack,
    this.backdropUrl = '',
    this.isLandscapeBackdrop = false,
    this.immersiveFullPage = false,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String title;
  final VoidCallback onBack;
  final String backdropUrl;
  final bool isLandscapeBackdrop;
  final bool immersiveFullPage;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool trafficLights = hasMacOsTrafficLights(ref);
    final double leadingLeftInset = trafficLights
        ? kMacOsTrafficLightsLeftInset
        : 0;
    final bool hasBackdrop = MacCmsClient.sanitizeHttpUrl(backdropUrl)
        .isNotEmpty;

    final Widget backButton = Padding(
      padding: EdgeInsets.fromLTRB(leadingLeftInset + 8, 8, 8, 8),
      child: Material(
        color: hasBackdrop
            ? (gemi.isOled
                  ? const Color(0xE0000000)
                  : isDark
                  ? const Color(0xB809090B)
                  : Colors.white.withValues(alpha: 0.90))
            : Colors.transparent,
        shape: CircleBorder(
          side: hasBackdrop
              ? BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : const Color(0xFF09090B).withValues(alpha: 0.10),
                  width: 0.6,
                )
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          tooltip: '返回',
          onPressed: onBack,
          icon: Icon(
            FLucideIcons.arrowLeft,
            size: 18,
            color: hasBackdrop
                ? (isDark ? Colors.white : const Color(0xFF09090B))
                : null,
          ),
        ),
      ),
    );

    if (!hasBackdrop) {
      return SliverAppBar(
        pinned: true,
        floating: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: gemi.canvas,
        leadingWidth: leadingLeftInset + 56,
        leading: backButton,
        flexibleSpace: const MacOsWindowDragRegion(child: SizedBox.expand()),
      );
    }

    if (immersiveFullPage) {
      final double expandedHeight = wide ? 200 : 148;
      return SliverAppBar(
        pinned: true,
        stretch: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        expandedHeight: expandedHeight,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        leadingWidth: leadingLeftInset + 56,
        leading: backButton,
        flexibleSpace: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final FlexibleSpaceBarSettings? settings = context
                .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
            final double minExtent = settings?.minExtent ?? kToolbarHeight;
            final double maxExtent = settings?.maxExtent ?? expandedHeight;
            final double current = settings?.currentExtent ?? maxExtent;
            final double collapseT = maxExtent > minExtent
                ? (1.0 - (current - minExtent) / (maxExtent - minExtent)).clamp(
                    0.0,
                    1.0,
                  )
                : 1.0;
            final double collapsedVeil = ((collapseT - 0.25) / 0.40).clamp(
              0.0,
              1.0,
            );
            final double titleOpacity = ((collapseT - 0.65) / 0.35).clamp(
              0.0,
              1.0,
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                if (collapsedVeil > 0.01)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: gemi.canvas.withValues(
                          alpha: gemi.isOled
                              ? collapsedVeil
                              : collapsedVeil * 0.94,
                        ),
                        border: Border(
                          bottom: BorderSide(
                            color: gemi.glassBorder.withValues(
                              alpha: collapsedVeil * 0.85,
                            ),
                            width: 0.55,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (title.isNotEmpty && titleOpacity > 0.02)
                  Positioned(
                    left: leadingLeftInset + 56,
                    right: 18,
                    bottom: 14,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: titleOpacity,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                if (trafficLights)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: kToolbarHeight,
                    child: MacOsWindowDragRegion(child: SizedBox.expand()),
                  ),
              ],
            );
          },
        ),
      );
    }

    final double expandedHeight = wide ? 300 : 220;
    return SliverAppBar(
      pinned: true,
      stretch: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      expandedHeight: expandedHeight,
      backgroundColor: gemi.canvas,
      leadingWidth: leadingLeftInset + 56,
      leading: backButton,
      flexibleSpace: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final FlexibleSpaceBarSettings? settings = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
          final double minExtent = settings?.minExtent ?? kToolbarHeight;
          final double maxExtent = settings?.maxExtent ?? expandedHeight;
          final double current = settings?.currentExtent ?? maxExtent;
          final double collapseT = maxExtent > minExtent
              ? (1.0 - (current - minExtent) / (maxExtent - minExtent)).clamp(
                  0.0,
                  1.0,
                )
              : 1.0;
          // 在标题开始淡入（0.65）前已将实色 canvas 遮罩铺满至 100%，保证折叠全过程对比度 ≥ 15:1。
          final double titleOpacity = ((collapseT - 0.65) / 0.35).clamp(
            0.0,
            1.0,
          );

          Widget backdropImage = Cover(
            backdropUrl,
            radius: 0,
            aspectRatio: 16 / 9,
            dio: dio,
            proxyKey: proxyKey,
            headers: headers,
          );
          if (!isLandscapeBackdrop && !gemi.isOled) {
            backdropImage = ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Transform.scale(scale: 1.12, child: backdropImage),
            );
          }

          // 保持展开时的构图，只裁剪可见窗口，避免折叠时图片跟着改变宽高比。
          final reduced = GemiNekoMotion.reduced(context);
          final stretch = (constraints.maxHeight - maxExtent).clamp(
            0.0,
            double.infinity,
          );
          final offset = reduced
              ? 0.0
              : (maxExtent - minExtent) * collapseT * .35;
          // 收起阶段提前于 0.65 铺满实色 canvas，保证亮色横图折叠后标题栏全程纯底高对比且 OLED 零滤镜残留。
          final double collapsedVeil = ((collapseT - 0.25) / 0.40).clamp(
            0.0,
            1.0,
          );
          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: -offset,
                height: maxExtent + stretch,
                child: ClipRect(
                  child: Opacity(
                    opacity: (1.0 - collapseT).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: reduced
                          ? 1
                          : 1 + (stretch / maxExtent * .35).clamp(0, .18),
                      child: backdropImage,
                    ),
                  ),
                ),
              ),
              if (!gemi.isOled)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          gemi.canvas.withValues(alpha: isDark ? 0.16 : 0.10),
                          gemi.canvas.withValues(alpha: isDark ? 0.28 : 0.24),
                          gemi.canvas.withValues(alpha: isDark ? 0.64 : 0.68),
                          gemi.canvas.withValues(alpha: 0.92),
                          gemi.canvas,
                        ],
                        stops: const <double>[0.0, 0.28, 0.62, 0.86, 1.0],
                      ),
                    ),
                  ),
                )
              else ...[
                const Positioned.fill(
                  child: ColoredBox(color: Color(0x88000000)),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 8,
                  child: ColoredBox(color: Color(0xFF000000)),
                ),
              ],
              if (collapsedVeil > 0.01)
                Positioned.fill(
                  child: ColoredBox(
                    color: gemi.canvas.withValues(alpha: collapsedVeil),
                  ),
                ),
              if (title.isNotEmpty && titleOpacity > 0.02)
                Positioned(
                  left: leadingLeftInset + 56,
                  right: 18,
                  bottom: 14,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: titleOpacity,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              if (trafficLights)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: kToolbarHeight,
                  child: MacOsWindowDragRegion(child: SizedBox.expand()),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 超过 3 行自动提供展开/收起的简介文本块。
class ExpandableSummaryText extends StatefulWidget {
  const ExpandableSummaryText(
    this.text, {
    super.key,
    this.label,
    this.collapsedLines = 3,
  });

  final String text;
  final String? label;
  final int collapsedLines;

  @override
  State<ExpandableSummaryText> createState() => _ExpandableSummaryTextState();
}

class _ExpandableSummaryTextState extends State<ExpandableSummaryText> {
  bool _expanded = false;

  bool get _needsToggle {
    final String trimmed = widget.text.trim();
    if (trimmed.length > 96) return true;
    return '\n'.allMatches(trimmed).length >= widget.collapsedLines;
  }

  @override
  Widget build(BuildContext context) {
    final String content = widget.text.trim();
    if (content.isEmpty) return const SizedBox.shrink();
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool canCollapse = _needsToggle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null && widget.label!.isNotEmpty) ...[
          Text(
            widget.label!,
            style: textTheme.labelMedium?.copyWith(
              color: context.gemiColors.readableAccent,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
        ],
        AnimatedSize(
          duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
          curve: GemiNekoMotion.smoothOut,
          alignment: Alignment.topLeft,
          child: Text(
            content,
            maxLines: canCollapse && !_expanded ? widget.collapsedLines : null,
            overflow: canCollapse && !_expanded
                ? TextOverflow.ellipsis
                : TextOverflow.visible,
            style: textTheme.bodyMedium?.copyWith(height: 1.55),
          ),
        ),
        if (canCollapse)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              ),
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded
                    ? FLucideIcons.chevronUp
                    : FLucideIcons.chevronDown,
                size: 16,
              ),
              label: Text(_expanded ? '收起' : '展开全部'),
            ),
          ),
      ],
    );
  }
}

/// 50 集/话区间分段选择器（无框 Forui 胶囊，总数不超过每段大小时不渲染）。
class DetailRangeChunkBar extends StatelessWidget {
  const DetailRangeChunkBar({
    super.key,
    required this.totalCount,
    required this.selectedChunk,
    required this.onSelected,
    this.chunkSize = kDetailRangeChunkSize,
    this.reversed = false,
  });

  final int totalCount;
  final int selectedChunk;
  final ValueChanged<int> onSelected;
  final int chunkSize;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    if (totalCount <= chunkSize) return const SizedBox.shrink();
    final int chunkCount = (totalCount + chunkSize - 1) ~/ chunkSize;
    final int safeChunk = selectedChunk.clamp(0, chunkCount - 1);

    return SizedBox(
      height:
          36 +
          (MediaQuery.textScalerOf(context).scale(13) - 13).clamp(0.0, 20.0),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chunkCount,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (BuildContext context, int i) {
          final (int start, int end) = detailRangeBounds(
            i,
            totalCount,
            chunkSize: chunkSize,
          );
          final String label = reversed
              ? '${totalCount - start}-${totalCount - end + 1}'
              : '${start + 1}-$end';
          return GemiFilterPill(
            label: label,
            selected: i == safeChunk,
            onTap: () => onSelected(i),
          );
        },
      ),
    );
  }
}
