import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';

class AdShieldSwitch extends ConsumerStatefulWidget {
  const AdShieldSwitch({
    super.key,
    this.labelOverride,
    this.activeOverride,
    this.iconOnly = false,
  });

  final String? labelOverride;
  final bool? activeOverride;
  final bool iconOnly;

  @override
  ConsumerState<AdShieldSwitch> createState() => _AdShieldSwitchState();
}

class _AdShieldSwitchState extends ConsumerState<AdShieldSwitch> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final bool prefEnabled = ref.watch(playerPrefsProvider).hlsAdCleanEnabled;
    final bool visualActive = widget.activeOverride ?? prefEnabled;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color green = gemi.adShieldSuccess;
    final String label =
        widget.labelOverride ?? (prefEnabled ? '去广告已开' : '原流直连');
    final bool iconOnly = widget.iconOnly;
    final double radius = iconOnly ? 10 : 28;
    final Widget icon = AnimatedRotation(
      turns: visualActive ? 1 : 0,
      duration: GemiNekoMotion.medium,
      curve: GemiNekoMotion.springOvershoot,
      child: Icon(
        visualActive ? FLucideIcons.shieldCheck : FLucideIcons.shieldOff,
        color: visualActive ? green : gemi.mutedText,
        size: iconOnly ? 17 : 18,
      ),
    );
    final Widget button = Semantics(
      label: label,
      toggled: prefEnabled,
      button: true,
      child: AnimatedScale(
        scale: pressed ? 0.90 : 1,
        duration: GemiNekoMotion.fast,
        curve: GemiNekoMotion.springOvershoot,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onHighlightChanged: (bool value) => setState(() => pressed = value),
          onTap: () {
            HapticFeedback.selectionClick();
            ref
                .read(playerPrefsProvider.notifier)
                .toggleHlsAdClean(!prefEnabled);
          },
          child: AnimatedContainer(
            duration: GemiNekoMotion.fast,
            width: iconOnly ? 34 : null,
            height: iconOnly ? 34 : null,
            padding: iconOnly
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: visualActive
                  ? green.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.16
                          : 0.12,
                    )
                  : gemi.subtleSurface,
              border: Border.all(
                color: visualActive
                    ? green.withValues(alpha: 0.35)
                    : gemi.glassBorder,
                width: 0.6,
              ),
              boxShadow: visualActive && !gemi.isOled
                  ? [
                      BoxShadow(
                        color: green.withValues(alpha: 0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: iconOnly
                ? Center(child: icon)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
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
    return Tooltip(message: label, child: button);
  }
}
