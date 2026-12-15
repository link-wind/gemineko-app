import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';

class AdShieldSwitch extends ConsumerStatefulWidget {
  const AdShieldSwitch({
    super.key,
    this.labelOverride,
    this.activeOverride,
  });

  final String? labelOverride;
  final bool? activeOverride;

  @override
  ConsumerState<AdShieldSwitch> createState() => _AdShieldSwitchState();
}

class _AdShieldSwitchState extends ConsumerState<AdShieldSwitch> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final bool prefEnabled = ref.watch(playerPrefsProvider).hlsAdCleanEnabled;
    final bool visualActive = widget.activeOverride ?? prefEnabled;
    final Color green = context.gemiColors.adShieldSuccess;
    final String label =
        widget.labelOverride ?? (prefEnabled ? '127.0.0.1 清洗' : '原流直连');
    return Semantics(
      toggled: prefEnabled,
      child: AnimatedScale(
        scale: pressed ? 0.90 : 1,
        duration: GemiNekoMotion.fast,
        curve: GemiNekoMotion.springOvershoot,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onHighlightChanged: (bool value) => setState(() => pressed = value),
          onTap: () {
            HapticFeedback.selectionClick();
            ref
                .read(playerPrefsProvider.notifier)
                .toggleHlsAdClean(!prefEnabled);
          },
          child: AnimatedContainer(
            duration: GemiNekoMotion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              color: visualActive
                  ? green.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.16
                          : 0.12,
                    )
                  : context.gemiColors.subtleSurface,
              border: Border.all(
                color: visualActive
                    ? green.withValues(alpha: 0.35)
                    : context.gemiColors.glassBorder,
              ),
              boxShadow: visualActive && !context.gemiColors.isOled
                  ? [
                      BoxShadow(
                        color: green.withValues(alpha: 0.12),
                        blurRadius: 14,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedRotation(
                  turns: visualActive ? 1 : 0,
                  duration: GemiNekoMotion.medium,
                  curve: GemiNekoMotion.springOvershoot,
                  child: Icon(
                    visualActive
                        ? Icons.verified_user_rounded
                        : Icons.shield_outlined,
                    color: visualActive ? green : null,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
