import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../data/backup/local_backup.dart';

class BackupActions extends StatelessWidget {
  const BackupActions({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 12,
    children: [
      for (final importing in [true, false])
        OutlinedButton.icon(
          icon: Icon(
            importing
                ? Icons.file_download_outlined
                : Icons.file_upload_outlined,
          ),
          label: Text(importing ? '导入备份' : '导出备份'),
          onPressed: () async {
            final result = await showDialog<String>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _BackupDialog(importing),
            );
            if (context.mounted && result != null) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(result)));
            }
          },
        ),
    ],
  );
}

class _BackupDialog extends ConsumerStatefulWidget {
  const _BackupDialog(this.importing);
  final bool importing;
  @override
  ConsumerState<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends ConsumerState<_BackupDialog> {
  final input = TextEditingController();
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (!widget.importing) load();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action, String failure) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = failure;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void load() => run(() async {
    final db = ref.read(appDatabaseProvider);
    final snapshot = await db.enqueue(() => LocalBackup.read(db));
    if (mounted) input.text = LocalBackupCodec.exportJson(snapshot);
  }, '读取备份失败，请重试');

  void paste() => run(() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted) input.text = data?.text ?? '';
    if (data?.text?.trim().isNotEmpty != true) {
      throw const FormatException('剪贴板为空，请粘贴备份 JSON');
    }
  }, '读取剪贴板失败，请手动粘贴');

  void submit() => run(() async {
    if (widget.importing) {
      final snapshot = LocalBackupCodec.importJson(input.text);
      final db = ref.read(appDatabaseProvider);
      // 防止旧测活结果在事务提交后覆盖同标识的新片源。
      ref.read(importedSourcesProvider.notifier).cancelChecks();
      ref.read(sourceCheckProgressProvider.notifier).update(0, 0);
      await db.enqueue(() => snapshot.restore(db));
      if (!mounted) return;
      ref.invalidate(localDataProvider);
      await ref.read(localDataProvider.future);
    } else {
      await Clipboard.setData(ClipboardData(text: input.text));
    }
    if (mounted) {
      Navigator.pop(context, widget.importing ? '已导入备份' : 'JSON 备份已复制到剪贴板');
    }
  }, widget.importing ? '恢复备份失败，请检查存储空间后重试' : '复制失败，请手动选中并复制');

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.importing ? '导入备份' : '导出备份'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.importing
                  ? '仅导入可信 JSON，将覆盖本地片源、偏好、收藏与历史。'
                  : '备份包含片源地址和代理配置，请妥善保管。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: input,
              readOnly: !widget.importing || busy,
              minLines: 3,
              maxLines: 7,
              decoration: const InputDecoration(hintText: '粘贴或查看备份 JSON'),
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (widget.importing)
          TextButton(
            onPressed: busy ? null : paste,
            child: const Text('从剪贴板粘贴'),
          ),
        if (!widget.importing && input.text.isEmpty)
          TextButton(onPressed: busy ? null : load, child: const Text('重试'))
        else
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(widget.importing ? '确认覆盖导入' : '复制 JSON'),
          ),
      ],
    ),
  );
}
