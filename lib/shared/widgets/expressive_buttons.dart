import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';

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
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.gemiColors.subtleSurface,
      borderRadius: BorderRadius.circular(28),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: SlidingSelection(
        index: index,
        height: 40,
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
    ),
  );
}

/// 每个选项与滑块共享同一等分宽度，避免标签长度影响中心点。
class SlidingSelection extends StatelessWidget {
  const SlidingSelection({
    super.key,
    required this.index,
    required this.onChanged,
    required this.children,
    required this.height,
  });
  final int index;
  final double height;
  final ValueChanged<int> onChanged;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        AnimatedAlign(
          alignment: Alignment(index * 2 / (children.length - 1) - 1, 0),
          duration: GemiNekoMotion.medium,
          curve: GemiNekoMotion.springOvershoot,
          child: FractionallySizedBox(
            widthFactor: 1 / children.length,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.gemiColors.accent,
                borderRadius: BorderRadius.circular(32),
                border: Theme.of(context).brightness == Brightness.light &&
                        GemiNekoTheme.contrastRatio(
                              context.gemiColors.accent,
                              context.gemiColors.canvas,
                            ) <
                            2.2
                    ? Border.all(color: context.gemiColors.glassBorder)
                    : null,
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (int i = 0; i < children.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(32),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChanged(i);
                    },
                    child: Builder(
                      builder: (context) {
                        final Color color = i == index
                            ? context.gemiColors.accentForeground
                            : Theme.of(context).colorScheme.onSurface;
                        return Center(
                          child: IconTheme.merge(
                            data: IconThemeData(color: color),
                            child: DefaultTextStyle.merge(
                              style: TextStyle(color: color),
                              child: children[i],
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
    ),
  );
}
