/// 详情页（影视 / 番剧 / 漫画）共享沉浸头图 SliverAppBar、可折叠简介与 50 集/话分段导航。
library;

import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../theme/cover_palette.dart';
import 'catalog.dart';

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
    final ambient = CoverAmbientScope.colorOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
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

/// 沉浸详情页固定顶栏 + 全出血 Backdrop 头图（滚动收起时自动显现片名与实色背板）。
class DetailBackdropSliverAppBar extends StatelessWidget {
  const DetailBackdropSliverAppBar({
    super.key,
    required this.title,
    required this.onBack,
    this.backdropUrl = '',
    this.isLandscapeBackdrop = false,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String title;
  final VoidCallback onBack;
  final String backdropUrl;
  final bool isLandscapeBackdrop;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool hasBackdrop = MacCmsClient.sanitizeHttpUrl(backdropUrl)
        .isNotEmpty;

    final Widget backButton = Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: hasBackdrop
            ? (isDark
                  ? const Color(0x9910141E)
                  : Colors.white.withValues(alpha: 0.82))
            : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          tooltip: '返回',
          onPressed: onBack,
          icon: Icon(
            Icons.arrow_back,
            color: hasBackdrop
                ? (isDark ? Colors.white : const Color(0xFF141821))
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
        backgroundColor: gemi.canvas.withValues(alpha: 0.92),
        leading: backButton,
      );
    }

    final double expandedHeight = wide ? 240 : 176;
    return SliverAppBar(
      pinned: true,
      stretch: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      expandedHeight: expandedHeight,
      backgroundColor: gemi.canvas.withValues(alpha: 0.94),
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
          final double titleOpacity = ((collapseT - 0.55) / 0.45).clamp(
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
          if (!isLandscapeBackdrop) {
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
                    opacity: (1.0 - collapseT * 0.72).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: reduced
                          ? 1
                          : 1 + (stretch / maxExtent * .35).clamp(0, .18),
                      child: backdropImage,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        gemi.canvas.withValues(alpha: isDark ? 0.24 : 0.16),
                        gemi.canvas.withValues(alpha: isDark ? 0.58 : 0.62),
                        gemi.canvas,
                      ],
                      stops: const <double>[0.0, 0.64, 1.0],
                    ),
                  ),
                ),
              ),
              if (title.isNotEmpty && titleOpacity > 0.02)
                Positioned(
                  left: 56,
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
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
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
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 18,
              ),
              label: Text(_expanded ? '收起' : '展开全部'),
            ),
          ),
      ],
    );
  }
}

/// 50 集/话区间分段选择器（总数不超过每段大小时不渲染）。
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
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chunkCount,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final (int start, int end) = detailRangeBounds(
            i,
            totalCount,
            chunkSize: chunkSize,
          );
          final String label = reversed
              ? '${totalCount - start}-${totalCount - end + 1}'
              : '${start + 1}-$end';
          return ChoiceChip(
            label: Text(label),
            selected: i == safeChunk,
            onSelected: (_) => onSelected(i),
          );
        },
      ),
    );
  }
}
