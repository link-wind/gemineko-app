import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../core/app_version.dart';

class AppUpdateBanner extends ConsumerWidget {
  const AppUpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tag = ref.watch(
      appUpdateProvider.select((s) => s.showBanner ? s.release?.tag : null),
    );
    if (tag == null) return const SizedBox.shrink();
    final controller = ref.read(appUpdateProvider.notifier);
    return Align(
      alignment: Alignment.topRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(16),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '发现新版本 $tag',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    controller.dismiss();
                    showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('应用更新'),
                        scrollable: true,
                        content: const SizedBox(
                          width: 460,
                          child: UpdatePanel(dialog: true),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Text('查看更新'),
                ),
                IconButton(
                  tooltip: '忽略此版本',
                  onPressed: controller.ignore,
                  icon: const Icon(Icons.notifications_off_outlined),
                ),
                IconButton(
                  tooltip: '稍后提醒',
                  onPressed: controller.dismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class UpdatePanel extends ConsumerWidget {
  const UpdatePanel({super.key, this.dialog = false});
  final bool dialog;

  Future<void> _copy(BuildContext context, String link) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: link));
      messenger.showSnackBar(const SnackBar(content: Text('已复制发布页链接')));
    } catch (_) {
      if (context.mounted) {
        messenger.showSnackBar(SnackBar(content: Text('复制失败，请手动复制 $link')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appUpdateProvider);
    final controller = ref.read(appUpdateProvider.notifier);
    final release = state.release;
    final phase = state.phase;
    final failed = phase == AppUpdatePhase.error;
    final checking = phase == AppUpdatePhase.checking;
    final total = state.total;
    final progress = total != null && total > 0
        ? (state.received / total).clamp(0.0, 1.0)
        : null;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('当前版本 v$kAppVersion'),
              TextButton(
                onPressed: state.busy ? null : controller.check,
                child: Text(
                  checking
                      ? '正在检查…'
                      : failed && release == null
                      ? '重试'
                      : '检查更新',
                ),
              ),
            ],
          ),
          if (phase == AppUpdatePhase.upToDate) const Text('已是最新版本'),
          if (release != null) ...[
            Text('新版本 ${release.tag}', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            if (release.notes.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  primary: false,
                  child: Text(release.notes, style: theme.textTheme.bodySmall),
                ),
              ),
            const SizedBox(height: 10),
            if (release.platform == 'ohos')
              const Text('鸿蒙暂不支持自安装，请从发布页获取源码，通过 USB 编译并覆盖安装。')
            else if (!release.canAutoInstall)
              const Text('该版本没有适用于当前系统的安装包，请查看发布页或重新检查。')
            else ...[
              if (release.mirror.isNotEmpty)
                Text('安装包和校验清单均来自 ${release.mirror}，请确认信任此镜像。'),
              if (release.platform == 'windows')
                const Text('校验通过后将退出应用并启动安装程序。'),
              if (release.platform == 'macos')
                const Text('打开磁盘映像后，将 GemiNeko.app 拖入「应用程序」覆盖旧版。'),
            ],
            if (phase == AppUpdatePhase.downloading ||
                phase == AppUpdatePhase.verifying) ...[
              LinearProgressIndicator(value: progress),
              Text(
                phase == AppUpdatePhase.verifying
                    ? '正在校验 SHA-256…'
                    : '已下载 ${(state.received / 1048576).toStringAsFixed(1)} MiB${progress == null ? '' : ' · ${(progress * 100).floor()}%'}',
              ),
              TextButton(
                onPressed: controller.cancel,
                child: const Text('取消下载'),
              ),
            ],
          ],
          if (state.message != null)
            Text(
              state.message!,
              style: TextStyle(color: failed ? theme.colorScheme.error : null),
            ),
          if (release != null && !state.busy)
            Wrap(
              spacing: 8,
              children: [
                if (release.canAutoInstall)
                  FilledButton(
                    onPressed: controller.install,
                    child: Text(
                      failed
                          ? '重试'
                          : phase == AppUpdatePhase.readyToInstall
                          ? '再次安装'
                          : '下载并打开安装包',
                    ),
                  ),
                TextButton(
                  onPressed: () => _copy(context, release.link),
                  child: const Text('复制发布页链接'),
                ),
                TextButton(
                  onPressed: () {
                    controller.ignore();
                    if (dialog) Navigator.pop(context);
                  },
                  child: const Text('忽略此版本'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
