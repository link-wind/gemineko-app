import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import 'expressive_buttons.dart';

const destinations = [
  ('发现', Icons.explore_outlined, Icons.explore),
  ('片库', Icons.grid_view_outlined, Icons.grid_view_rounded),
  ('片架', Icons.bookmark_border_rounded, Icons.bookmark_rounded),
  ('设置', Icons.settings_outlined, Icons.settings_rounded),
];

class FloatingGlassDock extends StatelessWidget {
  const FloatingGlassDock({
    super.key,
    required this.index,
    required this.onChanged,
    this.visible = true,
  });
  final int index;
  final ValueChanged<int> onChanged;
  final bool visible;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: AnimatedSlide(
      offset: visible ? Offset.zero : const Offset(0, 2),
      duration: GemiNekoMotion.medium,
      curve: GemiNekoMotion.smoothOut,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: GlassPanel(
          radius: 42,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: SlidingSelection(
              index: index,
              height: 60,
              onChanged: onChanged,
              children: [
                for (int i = 0; i < destinations.length; i++)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          i == index ? destinations[i].$3 : destinations[i].$2,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          destinations[i].$1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.radius = 24});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final BorderRadius corners = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: corners,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.gemiColors.glassSurface,
            borderRadius: corners,
            border: Border.all(
              color: context.gemiColors.glassBorder,
              width: 0.8,
            ),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}
