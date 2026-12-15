import 'package:flutter/physics.dart';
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

class _SquishPlayButtonState extends State<SquishPlayButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  bool pressed = false;

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _setPressed(bool next) {
    if (pressed == next) return;
    setState(() => pressed = next);
    if (GemiNekoMotion.reduced(context)) {
      _scaleCtrl.value = next ? 0.96 : 1.0;
      return;
    }
    if (next) {
      _scaleCtrl.animateTo(
        0.94,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scaleCtrl.animateWith(
        SpringSimulation(
          GemiNekoMotion.fastSpatial,
          _scaleCtrl.value,
          1.0,
          0.0,
          tolerance: GemiNekoMotion.springTolerance,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.onPressed == null ? null : (_) => _setPressed(true),
    onPointerCancel: (_) => _setPressed(false),
    onPointerUp: (_) => _setPressed(false),
    child: AnimatedBuilder(
      animation: _scaleCtrl,
      builder: (BuildContext context, Widget? child) => Transform.scale(
        scale: _scaleCtrl.value.clamp(0.88, 1.06),
        child: child,
      ),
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
    duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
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

/// 极简无框下划线频道切换条（影视 / 番剧 / 漫画）：
/// 告别厚重玻璃胶囊与拥挤排版，采用 Apple TV / Forui 风格轻盈文字 Tab + 主题色底线指示。
class SpringChannelSwitcher extends ConsumerWidget {
  const SpringChannelSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoChannel active = ref.watch(activeChannelProvider);
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color activeColor = Theme.of(context).colorScheme.onSurface;
    final Color inactiveColor = gemi.mutedText;
    final Duration animDuration = GemiNekoMotion.resolve(
      context,
      GemiNekoMotion.fast,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final GemiNekoChannel channel in GemiNekoChannel.values) ...[
          Semantics(
            button: true,
            selected: channel == active,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (channel == active) return;
                  HapticFeedback.selectionClick();
                  ref.read(activeChannelProvider.notifier).setChannel(channel);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      AnimatedDefaultTextStyle(
                        duration: animDuration,
                        curve: GemiNekoMotion.smoothOut,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.2,
                          fontWeight: channel == active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: channel == active
                              ? activeColor
                              : inactiveColor,
                        ),
                        child: Text(channel.label),
                      ),
                      const SizedBox(height: 5),
                      AnimatedContainer(
                        duration: animDuration,
                        curve: GemiNekoMotion.smoothOut,
                        width: channel == active ? 18 : 0,
                        height: 2,
                        decoration: BoxDecoration(
                          color: gemi.readableAccent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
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
      padding: const EdgeInsets.all(3),
      child: SlidingSelection(
        index: index,
        height: 36,
        liquidPill: liquidGlass,
        draggable: liquidGlass,
        onChanged: onChanged,
        children: [
          for (int i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (liquidGlass) {
      return GlassPanel(
        radius: 22,
        blurSigma: 14,
        rimStrength: 0.95,
        child: inner,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.gemiColors.subtleSurface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: context.gemiColors.glassBorder,
          width: 0.5,
        ),
      ),
      child: inner,
    );
  }
}

/// 等分弹性滑块选择器（真实 SpringSimulation 物理驱动）：
/// - 每个选项与滑块共享精确等分槽位，避免标签字宽影响视觉对称性；
/// - 开启 `liquidPill` 且未开启降透明时，使用水晶通透内嵌透镜 + 锐利矢量镜面描边，
///   选中态图标/文案采用经对比度校验的主题色，无荧光彩块与彩边阴影；
/// - 开启 `draggable` 时支持 1:1 跟手滑动并在松手时继承速度进入真实物理弹簧回弹。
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

class _SlidingSelectionState extends State<SlidingSelection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slotCtrl;
  bool _isDragging = false;
  int? _dragTargetIndex;
  late int _springTargetIndex;

  int get _safeIndex => widget.children.isEmpty
      ? 0
      : widget.index.clamp(0, widget.children.length - 1);

  @override
  void initState() {
    super.initState();
    _springTargetIndex = _safeIndex;
    _slotCtrl = AnimationController.unbounded(
      vsync: this,
      value: _safeIndex.toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant SlidingSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int next = _safeIndex;
    if (_isDragging) return;
    final int maxSlot = widget.children.isEmpty ? 0 : widget.children.length - 1;
    if (_slotCtrl.value > maxSlot) {
      _slotCtrl.value = next.toDouble();
      _springTargetIndex = next;
      return;
    }
    if (next != _springTargetIndex) {
      _animateToSlot(next);
    }
  }

  @override
  void dispose() {
    _slotCtrl.dispose();
    super.dispose();
  }

  void _animateToSlot(int target, {double velocitySlots = 0.0}) {
    _springTargetIndex = target;
    if (mounted && GemiNekoMotion.reduced(context)) {
      _slotCtrl.value = target.toDouble();
      return;
    }
    _slotCtrl.animateWith(
      SpringSimulation(
        GemiNekoMotion.defaultSpatial,
        _slotCtrl.value,
        target.toDouble(),
        velocitySlots,
        tolerance: GemiNekoMotion.springTolerance,
      ),
    );
  }

  void _updateDrag(double localDx, double totalWidth) {
    final int count = widget.children.length;
    if (count <= 1 || totalWidth <= 0) return;
    final double slotWidth = totalWidth / count;
    final double rawSlot = ((localDx - slotWidth * 0.5) / slotWidth).clamp(
      0.0,
      (count - 1).toDouble(),
    );
    final int target = (localDx / slotWidth).floor().clamp(0, count - 1);
    final int current = _dragTargetIndex ?? _safeIndex;
    if (target != current) {
      HapticFeedback.selectionClick();
    }
    _slotCtrl.stop();
    _slotCtrl.value = rawSlot;
    if (!_isDragging || _dragTargetIndex != target) {
      setState(() {
        _isDragging = true;
        _dragTargetIndex = target;
      });
    }
  }

  void _endDrag(
    double totalWidth, {
    double primaryVelocity = 0.0,
    bool cancelled = false,
  }) {
    if (!_isDragging && _dragTargetIndex == null) return;
    final int count = widget.children.length;
    final double slotWidth = count > 0 ? totalWidth / count : 1.0;
    final double velocitySlots = slotWidth > 0
        ? (primaryVelocity / slotWidth).clamp(-10.0, 10.0)
        : 0.0;
    int target = cancelled ? _safeIndex : (_dragTargetIndex ?? _safeIndex);
    if (!cancelled && target == _safeIndex && velocitySlots.abs() > 2.2) {
      target = (_safeIndex + (velocitySlots > 0 ? 1 : -1)).clamp(0, count - 1);
    }
    setState(() {
      _isDragging = false;
      _dragTargetIndex = null;
    });
    _animateToSlot(target, velocitySlots: cancelled ? 0.0 : velocitySlots);
    if (!cancelled && target != _safeIndex) {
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
        !gemi.isOled &&
        gemi.glassIntensity > 0.02;
    final bool lowContrastOnLight =
        isLight && GemiNekoTheme.contrastRatio(gemi.accent, gemi.canvas) < 2.2;
    final int count = widget.children.length;
    final double lensRadius = widget.liquidPill ? widget.height * 0.5 : 8.0;
    final int activeVisualIndex = _dragTargetIndex ?? _safeIndex;

    final Widget pillVisual = !widget.liquidPill
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: isDark
                  ? (gemi.isOled
                        ? const Color(0xFF222228)
                        : const Color(0xFF27272E))
                  : const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(lensRadius),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : const Color(0xFF09090B).withValues(alpha: 0.06),
                width: 0.6,
              ),
              boxShadow: isDark
                  ? null
                  : const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x1409090B),
                        blurRadius: 6,
                        offset: Offset(0, 1.5),
                      ),
                    ],
            ),
          )
        : translucentLens
        ? _CrystalSelectionLens(radius: lensRadius, lightMode: isLight)
        : DecoratedBox(
            decoration: BoxDecoration(
              color: gemi.accent,
              gradient: gemi.isOled
                  ? null
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        GemiNekoTheme.liquidPillTopColor(
                          gemi.accent,
                          gemi.accentForeground,
                        ),
                        gemi.accent,
                      ],
                    ),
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
                AnimatedBuilder(
                  animation: _slotCtrl,
                  builder: (BuildContext context, Widget? child) {
                    final double maxIndex = (count - 1).toDouble();
                    final double clampedSlot = _slotCtrl.value.clamp(
                      -0.14,
                      maxIndex + 0.14,
                    );
                    return Positioned(
                      left: slotWidth * clampedSlot,
                      top: 0,
                      width: slotWidth,
                      height: widget.height,
                      child: child!,
                    );
                  },
                  child: AnimatedScale(
                    scale: _isDragging ? 1.06 : 1.0,
                    duration: GemiNekoMotion.resolve(
                      context,
                      const Duration(milliseconds: 140),
                    ),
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
                              final Color activeColor = !widget.liquidPill
                                  ? Theme.of(context).colorScheme.onSurface
                                  : translucentLens
                                  ? GemiNekoTheme.glassActiveAccent(
                                      gemi.accent,
                                      isDark: isDark,
                                    )
                                  : gemi.accentForeground;
                              final Color inactiveColor = !widget.liquidPill
                                  ? gemi.mutedText
                                  : isDark
                                  ? Colors.white.withValues(alpha: 0.72)
                                  : const Color(
                                      0xFF111318,
                                    ).withValues(alpha: 0.68);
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
            onHorizontalDragEnd: (DragEndDetails d) => _endDrag(
              totalWidth,
              primaryVelocity: d.primaryVelocity ?? 0.0,
            ),
            onHorizontalDragCancel: () =>
                _endDrag(totalWidth, cancelled: true),
            child: stack,
          );
        },
      ),
    );
  }
}

/// 液态玻璃内部选区水晶透镜（透明中性折射槽 + 锐利矢量镜面描边）。
class _CrystalSelectionLens extends StatelessWidget {
  const _CrystalSelectionLens({required this.radius, required this.lightMode});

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
                ? const <Color>[Color(0x14000000), Color(0x0B000000)]
                : const <Color>[Color(0x1EFFFFFF), Color(0x12FFFFFF)],
          ),
        ),
      ),
    );
  }
}
