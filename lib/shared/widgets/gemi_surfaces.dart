/// GemiNeko 统一设计底座组件：分组容器卡、标题头、桌面悬停+按压缩放交互容器与磨砂角标。
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';

/// 克制的分组表面卡片（Grouped Inset Surface），替代零散平铺的默认 ListTile / 裸表单。
class GemiSectionCard extends StatelessWidget {
  const GemiSectionCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.showDividers = false,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final List<Widget> items = showDividers
        ? <Widget>[
            for (int i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                Divider(
                  height: 1,
                  thickness: 0.6,
                  color: gemi.glassBorder.withValues(alpha: 0.55),
                ),
            ],
          ]
        : children;
    return Material(
      color: gemi.surfaceTint,
      surfaceTintColor: Colors.transparent,
      elevation: isDark ? 0 : 1.5,
      shadowColor: const Color(0x140F172A),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: gemi.glassBorder.withValues(alpha: isDark ? 0.76 : 0.85),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: items,
        ),
      ),
    );
  }
}

/// 章节级分区标题（小标题 + 可选副标签/右侧操作）。
class GemiSectionHeader extends StatelessWidget {
  const GemiSectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 22, 4, 10),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: text.bodySmall),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 海报与内容卡片统一交互容器：移动端按压缩放 + macOS/桌面端悬停微浮起与边框高光。
class GemiInteractiveSurface extends StatefulWidget {
  const GemiInteractiveSurface({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 18,
    this.enableHoverLift = true,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final bool enableHoverLift;
  final bool haptic;

  @override
  State<GemiInteractiveSurface> createState() => _GemiInteractiveSurfaceState();
}

class _GemiInteractiveSurfaceState extends State<GemiInteractiveSurface> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final double scale = reduced
        ? 1.0
        : _pressed
        ? 0.968
        : (_hovered && widget.enableHoverLift ? 1.018 : 1.0);
    final BorderRadius radius = BorderRadius.circular(widget.borderRadius);

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: scale,
        duration: reduced ? Duration.zero : GemiNekoMotion.fast,
        curve: _pressed ? GemiNekoMotion.smoothOut : GemiNekoMotion.springOvershoot,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: widget.onTap == null
                ? null
                : () {
                    if (widget.haptic) HapticFeedback.selectionClick();
                    widget.onTap!();
                  },
            onHighlightChanged: (bool v) {
              if (_pressed != v) setState(() => _pressed = v);
            },
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : GemiNekoMotion.fast,
              curve: GemiNekoMotion.smoothOut,
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: _hovered && widget.enableHoverLift
                    ? <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 海报右上/左上统一半透明深底微标（评分 / 集数 / 协议 / 清晰度）。
class GemiMediaBadge extends StatelessWidget {
  const GemiMediaBadge(
    this.label, {
    super.key,
    this.icon,
    this.accent = false,
  });

  final String label;
  final IconData? icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color bg = accent
        ? gemi.accent.withValues(alpha: 0.92)
        : const Color(0xBD0B0E14);
    final Color fg = accent ? gemi.accentForeground : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: Colors.white.withValues(alpha: accent ? 0.25 : 0.14),
          width: 0.6,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: fg),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
