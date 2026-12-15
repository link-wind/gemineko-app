/// 纯 Flutter 零依赖微光骨架屏体系（支持系统减弱动态效果与三套主题基底）。
library;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// 轻量扫光骨架容器：单一循环动画 + `RepaintBoundary` 隔离，减弱动态效果时静态呈现。
class GemiShimmer extends StatefulWidget {
  const GemiShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<GemiShimmer> createState() => _GemiShimmerState();
}

class _GemiShimmerState extends State<GemiShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool disable =
        MediaQuery.disableAnimationsOf(context) ||
        (Theme.of(context).extension<GemiNekoSemanticColors>()?.isOled ??
            false);
    if (disable) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final bool isOled =
        Theme.of(context).extension<GemiNekoSemanticColors>()?.isOled ?? false;
    if (reduced || isOled) return widget.child;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color base = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.05);
    final Color highlight = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.72);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (BuildContext context, Widget? child) {
          final double slide = _controller.value * 2.4 - 0.7;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (Rect bounds) => LinearGradient(
              begin: Alignment(slide - 0.6, -0.2),
              end: Alignment(slide + 0.6, 0.2),
              colors: <Color>[base, highlight, base],
              stops: const <double>[0.1, 0.5, 0.9],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = 12,
  });

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: context.gemiColors.subtleSurface,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _PosterCardSkeleton extends StatelessWidget {
  const _PosterCardSkeleton();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: SkeletonBox(radius: 18)),
      SizedBox(height: 8),
      SkeletonBox(height: 13, width: double.infinity, radius: 6),
      SizedBox(height: 5),
      SkeletonBox(height: 11, width: 78, radius: 6),
    ],
  );
}

/// 懒加载 Sliver 海报网格骨架屏（与 `AdaptivePosterGrid` 列宽对齐）。
class SliverPosterGridSkeleton extends StatelessWidget {
  const SliverPosterGridSkeleton({super.key, this.itemCount = 8});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (BuildContext context, constraints) {
        final double extent = constraints.crossAxisExtent;
        final int columns = (extent / 155).round().clamp(2, 8);
        final double width = (extent - (columns - 1) * 12) / columns;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
            mainAxisExtent: width * 1.5 + 56,
          ),
          itemCount: itemCount,
          itemBuilder: (_, _) => const GemiShimmer(child: _PosterCardSkeleton()),
        );
      },
    );
  }
}

/// 详情页加载骨架屏（头图 + 标题 + 操作按钮 + 简介 + 选集网格）。
class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) => GemiShimmer(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonBox(width: 130, height: 195, radius: 18),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  SizedBox(height: 6),
                  SkeletonBox(width: 200, height: 24, radius: 8),
                  SizedBox(height: 12),
                  SkeletonBox(width: 140, height: 14, radius: 6),
                  SizedBox(height: 10),
                  SkeletonBox(width: 110, height: 14, radius: 6),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Row(
          children: [
            SkeletonBox(width: 124, height: 46, radius: 23),
            SizedBox(width: 12),
            SkeletonBox(width: 46, height: 46, radius: 23),
          ],
        ),
        const SizedBox(height: 22),
        const SkeletonBox(height: 14, width: double.infinity, radius: 6),
        const SizedBox(height: 8),
        const SkeletonBox(height: 14, width: 260, radius: 6),
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int i = 0; i < 10; i++)
              const SkeletonBox(width: 84, height: 40, radius: 14),
          ],
        ),
      ],
    ),
  );
}

/// 新番每日横滑卡片骨架屏。
class CalendarSkeleton extends StatelessWidget {
  const CalendarSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 214,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 5,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, _) => const SizedBox(
        width: 116,
        child: GemiShimmer(child: _PosterCardSkeleton()),
      ),
    ),
  );
}

/// 搜索面板列表骨架屏。
class SearchListSkeleton extends StatelessWidget {
  const SearchListSkeleton({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) => GemiShimmer(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < itemCount; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SkeletonBox(width: 42, height: 60, radius: 10),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: 160, height: 15, radius: 6),
                      SizedBox(height: 8),
                      SkeletonBox(width: 110, height: 12, radius: 6),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
