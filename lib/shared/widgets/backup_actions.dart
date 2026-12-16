import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../data/backup/local_backup.dart';
import '../../protocols/maccms/subscription_parser.dart';
import 'backup_file_port.dart';
import 'gemi_surfaces.dart';

class BackupActions extends StatelessWidget {
  const BackupActions({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 12,
    runSpacing: 8,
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
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(result)));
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
  final TextEditingController input = TextEditingController();
  String? error;
  String? pickedFileName;
  bool busy = false;
  bool preserveLocalProxy = true;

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
    if (mounted) {
      input.text = data?.text ?? '';
      pickedFileName = null;
    }
    if (data?.text?.trim().isNotEmpty != true) {
      throw const FormatException('剪贴板为空，请粘贴备份 JSON');
    }
  }, '读取剪贴板失败，请手动粘贴');

  void pickFile() => run(() async {
    final ({String name, String content})? picked = await ref
        .read(backupFilePortProvider)
        .pickJsonFile();
    if (picked == null || !mounted) return;
    setState(() {
      pickedFileName = picked.name;
      input.text = picked.content;
    });
  }, '读取配置文件失败，请检查文件权限后重试');

  String _defaultExportFileName() {
    final DateTime now = DateTime.now();
    final String y = now.year.toString().padLeft(4, '0');
    final String m = now.month.toString().padLeft(2, '0');
    final String d = now.day.toString().padLeft(2, '0');
    return 'gemineko-config-$y$m$d.json';
  }

  void saveToFile() => run(() async {
    final String raw = input.text.trim();
    if (raw.isEmpty) throw const FormatException('配置内容为空，请重试');
    // 输出带缩进的可读 JSON 配置文件，便于用户跨端传输与查看。
    final Object? decoded = jsonDecode(raw);
    final String pretty = const JsonEncoder.withIndent('  ').convert(decoded);
    final String? saved = await ref
        .read(backupFilePortProvider)
        .saveJsonFile(fileName: _defaultExportFileName(), jsonContent: pretty);
    if (saved == null || !mounted) return;
    Navigator.pop(context, '已导出配置文件');
  }, '保存配置文件失败，请检查存储权限后重试');

  void submit() => run(() async {
    if (widget.importing) {
      final String raw = input.text.trim();
      final db = ref.read(appDatabaseProvider);
      try {
        final LocalBackup snapshot = LocalBackupCodec.importJson(raw);
        // 防止旧测活结果在事务提交后覆盖同标识的新片源。
        ref.read(importedSourcesProvider.notifier).cancelChecks();
        ref.read(sourceCheckProgressProvider.notifier).update(0, 0);
        await db.enqueue(
          () => snapshot.restore(db, preserveLocalProxy: preserveLocalProxy),
        );
        if (!mounted) return;
        ref.invalidate(localDataProvider);
        await ref.read(localDataProvider.future);
        if (mounted) Navigator.pop(context, '已导入配置文件');
        return;
      } on FormatException {
        // 若用户选择了外部片源订阅 JSON / Base58 文件，自动兼容合并导入片源。
        SubscriptionParseResult? parsedSub;
        try {
          parsedSub = SubscriptionParser.parseRaw(raw);
        } on FormatException {
          parsedSub = null;
        }
        if (parsedSub != null && parsedSub.sites.isNotEmpty) {
          ref
              .read(importedSourcesProvider.notifier)
              .importSites(parsedSub.sites);
          if (mounted) {
            Navigator.pop(
              context,
              '已识别为片源订阅并导入 ${parsedSub.sites.length} 个片源',
            );
          }
          return;
        }
        rethrow;
      }
    } else {
      await Clipboard.setData(ClipboardData(text: input.text));
      if (mounted) Navigator.pop(context, 'JSON 备份已复制到剪贴板');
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
                  ? '支持导入 GemiNeko 备份文件（覆盖恢复偏好、片源、规则仓库、收藏与历史）或外部片源订阅文件。'
                  : '支持导出为 .json 配置文件发送给其他设备，或复制到剪贴板（不含 TMDB Key 与 WebDAV 密码）。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (widget.importing) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: busy ? null : pickFile,
                    icon: const Icon(FLucideIcons.folderOpen, size: 15),
                    label: const Text('选择 JSON 文件'),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : paste,
                    icon: const Icon(FLucideIcons.clipboardPaste, size: 15),
                    label: const Text('从剪贴板粘贴'),
                  ),
                ],
              ),
              if (pickedFileName != null) ...[
                const SizedBox(height: 8),
                Text(
                  '已载入文件：$pickedFileName',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.gemiColors.readableAccent,
                  ),
                ),
              ],
              const SizedBox(height: 10),
            ],
            if (busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: input,
              readOnly: !widget.importing || busy,
              minLines: 3,
              maxLines: 7,
              decoration: InputDecoration(
                hintText: widget.importing
                    ? '选择 .json 文件或粘贴备份 JSON'
                    : '查看导出的备份 JSON',
              ),
            ),
            if (widget.importing) ...[
              const SizedBox(height: 8),
              GemiSwitchTile(
                icon: FLucideIcons.globe,
                title: '保留本机代理设置',
                subtitle: '跨设备导入时防止电脑 127.0.0.1 代理覆盖手机设置',
                value: preserveLocalProxy,
                onChanged: busy
                    ? null
                    : (bool v) => setState(() => preserveLocalProxy = v),
              ),
            ],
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
        if (!widget.importing && input.text.isEmpty)
          TextButton(onPressed: busy ? null : load, child: const Text('重试'))
        else if (!widget.importing) ...[
          TextButton(
            onPressed: busy ? null : submit,
            child: const Text('复制 JSON'),
          ),
          FilledButton.icon(
            onPressed: busy ? null : saveToFile,
            icon: const Icon(FLucideIcons.download, size: 15),
            label: const Text('保存为 JSON 文件'),
          ),
        ] else
          FilledButton(
            onPressed: busy ? null : submit,
            child: const Text('确认覆盖导入'),
          ),
      ],
    ),
  );
}
