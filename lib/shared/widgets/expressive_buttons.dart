import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import 'floating_glass_dock.dart';

class SquishPlayButton extends StatefulWidget {
  const SquishPlayButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon = Icons.play_arrow_rounded,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  State<SquishPlayButton> createState() => _SquishPlayButtonState();
}

class _SquishPlayButtonState extends State<SquishPlayButton> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.onPressed == null
        ? null
        : (_) => setState(() => pressed = true),
    onPointerCancel: (_) => setState(() => pressed = false),
    onPointerUp: (_) => setState(() => pressed = false),
    child: AnimatedScale(
      scale: pressed ? 0.94 : 1,
      duration: GemiNekoMotion.fast,
      curve: GemiNekoMotion.springOvershoot,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          padding: const EdgeInsets.symmetric(horizontal: 28),
          animationDuration: GemiNekoMotion.fast,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(pressed ? 13 : 26),
          ),
        ),
        onPressed: widget.onPressed == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                widget.onPressed!();
              },
        icon: Icon(widget.icon),
        label: Text(
          widget.label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}

class MorphIconButton extends StatelessWidget {
  const MorphIconButton({
    super.key,
    required this.active,
    required this.icon,
    required this.tooltip,
    this.foregroundColor,
    required this.onPressed,
  });
  final bool active;
  final IconData icon;
  final String tooltip;
  final Color? foregroundColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: GemiNekoMotion.fast,
    curve: GemiNekoMotion.springOvershoot,
    decoration: BoxDecoration(
      color: active
          ? context.gemiColors.accentSoft
          : context.gemiColors.subtleSurface,
      borderRadius: BorderRadius.circular(active ? 14 : 23),
    ),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: active,
      icon: Icon(icon, color: foregroundColor),
    ),
  );
}

class SpringChannelSwitcher extends ConsumerWidget {
  const SpringChannelSwitcher({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => SpringSegments(
    labels: [
      for (final GemiNekoChannel channel in GemiNekoChannel.values)
        channel.label,
    ],
    index: ref.watch(activeChannelProvider).index,
    liquidGlass: true,
    onChanged: (int i) => ref
        .read(activeChannelProvider.notifier)
        .setChannel(GemiNekoChannel.values[i]),
  );
}

class SpringSegments extends StatelessWidget {
  const SpringSegments({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.liquidGlass = false,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final bool liquidGlass;

  @override
  Widget build(BuildContext context) {
    final Widget inner = Padding(
      padding: const EdgeInsets.all(4),
      child: SlidingSelection(
        index: index,
        height: 40,
        liquidPill: liquidGlass,
        draggable: liquidGlass,
        onChanged: onChanged,
        children: [
          for (int i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontWeight: i == index ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (liquidGlass) {
      return GlassPanel(
        radius: 24,
        blurSigma: 14,
        rimStrength: 0.95,
        child: inner,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.gemiColors.subtleSurface,
        borderRadius: BorderRadius.circular(28),
      ),
      child: inner,
    );
  }
}

/// 等分弹性滑块选择器：
/// - 每个选项与滑块共享精确等分槽位，避免标签字宽影响视觉对称性；
/// - 开启 `liquidPill` 且未开启降透明时，使用水晶通透内嵌透镜 + 锐利矢量镜面描边，
///   选中态图标/文案采用经对比度校验的主题色，无荧光彩块与彩边阴影；
/// - 开启 `draggable` 时支持横向指尖滑动液态透镜并在跨槽时触发轻触觉反馈。
class SlidingSelection extends StatefulWidget {
  const SlidingSelection({
    super.key,
    required this.index,
    required this.onChanged,
    required this.children,
    required this.height,
    this.liquidPill = false,
    this.draggable = false,
  });

  final int index;
  final double height;
  final ValueChanged<int> onChanged;
  final List<Widget> children;
  final bool liquidPill;
  final bool draggable;

  @override
  State<SlidingSelection> createState() => _SlidingSelectionState();
}

class _SlidingSelectionState extends State<SlidingSelection> {
  double? _dragSlot;
  int? _dragTargetIndex;

  int get _safeIndex =>
      widget.children.isEmpty
          ? 0
          : widget.index.clamp(0, widget.children.length - 1);

  void _updateDrag(double localDx, double totalWidth) {
    final int count = widget.children.length;
    if (count <= 1 || totalWidth <= 0) return;
    final double slotWidth = totalWidth / count;
    final double rawSlot = ((localDx - slotWidth * 0.5) / slotWidth)
        .clamp(0.0, (count - 1).toDouble());
    final int target = (localDx / slotWidth).floor().clamp(0, count - 1);
    final int current = _dragTargetIndex ?? _safeIndex;
    if (target != current) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _dragSlot = rawSlot;
      _dragTargetIndex = target;
    });
  }

  void _endDrag({bool cancelled = false}) {
    if (_dragSlot == null && _dragTargetIndex == null) return;
    final int? target = _dragTargetIndex;
    setState(() {
      _dragSlot = null;
      _dragTargetIndex = null;
    });
    if (!cancelled && target != null && target != _safeIndex) {
      widget.onChanged(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool isLight = !isDark;
    final bool translucentLens =
        widget.liquidPill &&
        !gemi.reducedTransparency &&
        gemi.glassIntensity > 0.02;
    final bool lowContrastOnLight =
        isLight && GemiNekoTheme.contrastRatio(gemi.accent, gemi.canvas) < 2.2;
    final int count = widget.children.length;
    final double lensRadius = widget.height * 0.5;
    final bool isSliding = _dragSlot != null;
    final double activeSlot = _dragSlot ?? _safeIndex.toDouble();
    final int activeVisualIndex = _dragTargetIndex ?? _safeIndex;

    final Widget pillVisual = translucentLens
        ? _CrystalSelectionLens(radius: lensRadius, lightMode: isLight)
        : DecoratedBox(
            decoration: BoxDecoration(
              color: gemi.accent,
              gradient: widget.liquidPill
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        GemiNekoTheme.liquidPillTopColor(
                          gemi.accent,
                          gemi.accentForeground,
                        ),
                        gemi.accent,
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.circular(lensRadius),
              border: lowContrastOnLight
                  ? Border.all(color: gemi.glassBorder)
                  : null,
            ),
          );

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double totalWidth = constraints.maxWidth;
          final double slotWidth = count > 0 ? totalWidth / count : 0;

          final Widget stack = Stack(
            fit: StackFit.expand,
            children: [
              if (count > 0)
                AnimatedPositioned(
                  duration: isSliding
                      ? const Duration(milliseconds: 32)
                      : GemiNekoMotion.medium,
                  curve: isSliding
                      ? Curves.linear
                      : GemiNekoMotion.springOvershoot,
                  left: slotWidth * activeSlot,
                  top: 0,
                  width: slotWidth,
                  height: widget.height,
                  child: AnimatedScale(
                    scale: isSliding ? 1.05 : 1.0,
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    child: pillVisual,
                  ),
                ),
              Row(
                children: [
                  for (int i = 0; i < count; i++)
                    Expanded(
                      child: Semantics(
                        selected: i == activeVisualIndex,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(lensRadius),
                          splashFactory: NoSplash.splashFactory,
                          highlightColor: Colors.transparent,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onChanged(i);
                          },
                          child: Builder(
                            builder: (BuildContext context) {
                              final Color activeColor = translucentLens
                                  ? GemiNekoTheme.glassActiveAccent(
                                      gemi.accent,
                                      isDark: isDark,
                                    )
                                  : gemi.accentForeground;
                              final Color inactiveColor = isDark
                                  ? Colors.white.withValues(alpha: 0.74)
                                  : const Color(0xFF141821)
                                      .withValues(alpha: 0.70);
                              final Color color = i == activeVisualIndex
                                  ? activeColor
                                  : inactiveColor;
                              return Center(
                                child: IconTheme.merge(
                                  data: IconThemeData(color: color),
                                  child: DefaultTextStyle.merge(
                                    style: TextStyle(color: color),
                                    child: widget.children[i],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );

          if (!widget.draggable) return stack;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (DragStartDetails d) =>
                _updateDrag(d.localPosition.dx, totalWidth),
            onHorizontalDragUpdate: (DragUpdateDetails d) =>
                _updateDrag(d.localPosition.dx, totalWidth),
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: () => _endDrag(cancelled: true),
            child: stack,
          );
        },
      ),
    );
  }
}

/// 液态玻璃内部选区水晶透镜（透明中性折射槽 + 锐利矢量镜面描边）。
class _CrystalSelectionLens extends StatelessWidget {
  const _CrystalSelectionLens({
    required this.radius,
    required this.lightMode,
  });

  final double radius;
  final bool lightMode;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: SpecularRimPainter(
        radius: radius,
        strength: lightMode ? 0.72 : 0.56,
        lightMode: lightMode,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: lightMode
                ? const <Color>[
                    Color(0x14000000),
                    Color(0x0B000000),
                  ]
                : const <Color>[
                    Color(0x28FFFFFF),
                    Color(0x18FFFFFF),
                  ],
          ),
        ),
      ),
    );
  }
}
