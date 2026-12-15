/// Forui Sonner 风格堆叠悬浮轻通知：移动端顶部居中（不与液态玻璃底岛碰撞），桌面端右下角堆叠。
library;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// 显示轻盈堆叠 Toast；若运行在无 `FToaster` 的独立测试子树中，自动回退 `ScaffoldMessenger`。
void showGemiToast(
  BuildContext context,
  String title, {
  String? description,
  IconData? icon,
  bool destructive = false,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 3),
}) {
  if (!context.mounted) return;
  final FToasterState? toaster = context.findAncestorStateOfType<FToasterState>();
  if (toaster != null) {
    showFToast(
      context: context,
      variant: destructive ? FToastVariant.destructive : FToastVariant.primary,
      icon: Icon(
        icon ?? (destructive ? FLucideIcons.circleAlert : FLucideIcons.info),
        size: 16,
      ),
      title: Text(title),
      description: description == null ? null : Text(description),
      suffixBuilder: actionLabel != null && onAction != null
          ? (BuildContext toastContext, FToasterEntry entry) => TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                entry.dismiss();
                onAction();
              },
              child: Text(actionLabel),
            )
          : null,
      duration: duration,
    );
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(title),
        action: actionLabel != null && onAction != null
            ? SnackBarAction(label: actionLabel, onPressed: onAction)
            : null,
      ),
    );
}
