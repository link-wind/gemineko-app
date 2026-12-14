import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../shared/widgets/ad_shield_switch.dart';
import '../../shared/widgets/backup_actions.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/source_import_sheet.dart';

Offset _center(BuildContext context) {
  final RenderBox box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final ImportedSourcesController sources = ref.read(
      importedSourcesProvider.notifier,
    );
    final progress = ref.watch(sourceCheckProgressProvider);
    final checking = progress.done < progress.total;
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            18,
            kGemiNekoHeaderHeight + 8,
            18,
            124,
          ),
          children: [
            const _Heading('外观与多主题色'),
            const _Appearance(),
            _Heading('片源管理（${sites.length}）'),
            const Text('零内置源 · 片源与测活结果保存在本机'),
            if (sites.isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: checking ? null : sources.checkAllSources,
                icon: const Icon(Icons.speed),
                label: const Text('一键全量测活'),
              ),
              if (checking) ...[
                LinearProgressIndicator(value: progress.done / progress.total),
                Text('${progress.done} / ${progress.total} 源'),
              ],
            ],
            for (final ManagedSource source in sites)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  source.site.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.site.sourceKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (source.lastStatus.isNotEmpty)
                      Text(
                        source.lastStatus == 'OK'
                            ? '${source.lastLatencyMs}ms'
                            : source.lastError,
                        style: TextStyle(
                          color: source.lastStatus == 'OK'
                              ? context.gemiColors.adShieldSuccess
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: source.enabled,
                      onChanged: (_) =>
                          sources.toggleEnabled(source.site.sourceKey),
                    ),
                    IconButton(
                      tooltip: '删除片源',
                      onPressed: () async {
                        final bool? confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('删除片源？'),
                            content: Text(
                              '${source.site.name}\n\n关联收藏与历史记录仍保留原片源标识，不会误串到后续新导入片源。',
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true && context.mounted) {
                          sources.removeSource(source.site.sourceKey);
                        }
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showSourceImportSheet(context),
                icon: const Icon(Icons.add),
                label: const Text('导入订阅'),
              ),
            ),
            const _Heading('播放与网络分流'),
            const Wrap(
              spacing: 14,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text('本地 HLS 去广告微代理', style: TextStyle(fontSize: 16)),
                AdShieldSwitch(),
              ],
            ),
            const Text('仅清洗 HLS 清单，分片直连 CDN，启动失败时自动直连'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('跳过片头时长'),
              subtitle: const Text('播放时点按跳过，0 秒关闭提示'),
              trailing: DropdownButton<int>(
                value: prefs.skipIntroSeconds,
                items: [
                  for (final seconds in {
                    0,
                    30,
                    60,
                    90,
                    120,
                    prefs.skipIntroSeconds,
                  })
                    DropdownMenuItem(value: seconds, child: Text('$seconds 秒')),
                ],
                onChanged: (seconds) {
                  if (seconds != null) {
                    ref
                        .read(playerPrefsProvider.notifier)
                        .setSkipIntroSeconds(seconds);
                  }
                },
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('元数据 / 视频流代理分流'),
              subtitle: const Text('仅元数据使用下方代理，片源和视频流直连。'),
              value: prefs.proxySplitEnabled,
              onChanged: ref
                  .read(playerPrefsProvider.notifier)
                  .toggleProxySplit,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('元数据代理地址'),
              subtitle: Text(
                prefs.metadataProxyUrl.isEmpty
                    ? '留空直连'
                    : prefs.metadataProxyUrl,
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => _ProxyDialog(prefs.metadataProxyUrl),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('播放器交互预览'),
              subtitle: const Text('波浪进度、长按倍速与错误恢复'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/player'),
            ),
            const _Heading('数据备份与同步'),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('本地 JSON 备份与跨端同步'),
              subtitle: Text('通过剪贴板转移偏好、片源、收藏和历史。'),
              trailing: Icon(Icons.sync_outlined),
            ),
            const BackupActions(),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 14),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _Appearance extends ConsumerWidget {
  const _Appearance();
  static const double swatchSize = 48;

  Offset _swatchCenter(BuildContext context) {
    final RenderBox box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset(box.size.width / 2, swatchSize / 2));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);
    final GemiNekoChannel channel = ref.watch(activeChannelProvider);
    final ThemeConfigController controller = ref.read(
      themeConfigProvider.notifier,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final GemiNekoMoodPreset preset in GemiNekoTheme.moodPresets)
                Builder(
                  builder: (context) {
                    final bool active =
                        !config.followChannelAccent &&
                        config.presetId == preset.id;
                    return Semantics(
                      selected: active,
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => controller.selectPreset(
                          preset.id,
                          waveOrigin: _swatchCenter(context),
                        ),
                        child: SizedBox(
                          width: 78,
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: GemiNekoMotion.fast,
                                curve: GemiNekoMotion.springOvershoot,
                                key: ValueKey(preset.id),
                                width: swatchSize,
                                height: swatchSize,
                                decoration: BoxDecoration(
                                  color: preset.seedColor,
                                  borderRadius: BorderRadius.circular(
                                    active ? 15 : 24,
                                  ),
                                ),
                                child: active
                                    ? Icon(
                                        Icons.check_rounded,
                                        color: GemiNekoTheme.contrastForeground(
                                          preset.seedColor,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                preset.name,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        Builder(
          builder: (context) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 13,
              backgroundColor: context.gemiColors.accent,
            ),
            title: const Text('自定义主题色'),
            subtitle: Text(
              '当前使用${config.activeColorName(activeChannel: channel)}',
            ),
            trailing: const Icon(Icons.colorize_rounded),
            onTap: () async {
              final Offset origin = _center(context);
              final Color? color = await showDialog<Color>(
                context: context,
                builder: (context) => const _HexDialog(),
              );
              if (context.mounted && color != null) {
                controller.selectCustomColor(color, waveOrigin: origin);
              }
            },
          ),
        ),
        SpringSegments(
          labels: [
            for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values)
              mode.label,
          ],
          index: config.surfaceMode.index,
          onChanged: (int i) =>
              controller.setSurfaceMode(GemiNekoSurfaceMode.values[i]),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('海报动态氛围光'),
          value: config.coverAmbientEnabled,
          onChanged: controller.toggleCoverAmbient,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('降低液态玻璃透明效果'),
          value: config.reducedTransparency,
          onChanged: controller.toggleReducedTransparency,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('液态玻璃通透度'),
          trailing: Text(
            config.reducedTransparency
                ? '已停用'
                : '${(config.glassIntensity * 100).round()}%',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          subtitle: Slider(
            value: config.glassIntensity.clamp(0.0, 1.0),
            onChanged: config.reducedTransparency
                ? null
                : controller.setGlassIntensity,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('按频道自动切换强调色'),
          value: config.followChannelAccent,
          onChanged: controller.toggleFollowChannelAccent,
        ),
      ],
    );
  }
}

class _HexDialog extends StatefulWidget {
  const _HexDialog();
  @override
  State<_HexDialog> createState() => _HexDialogState();
}

class _HexDialogState extends State<_HexDialog> {
  String hex = '';
  @override
  Widget build(BuildContext context) {
    final Color? color = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
        ? Color(int.parse('ff$hex', radix: 16))
        : null;
    return AlertDialog(
      title: const Text('自定义主题色'),
      content: TextField(
        autofocus: true,
        decoration: InputDecoration(
          hintText: '#00B4F0',
          errorText: hex.isNotEmpty && color == null ? '请输入六位十六进制颜色' : null,
          suffixIcon: Icon(Icons.circle, color: color),
        ),
        onChanged: (String value) =>
            setState(() => hex = value.trim().replaceFirst(RegExp(r'^#'), '')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: color == null ? null : () => Navigator.pop(context, color),
          child: const Text('应用'),
        ),
      ],
    );
  }
}

class _ProxyDialog extends ConsumerStatefulWidget {
  const _ProxyDialog(this.initial);
  final String initial;
  @override
  ConsumerState<_ProxyDialog> createState() => _ProxyDialogState();
}

class _ProxyDialogState extends ConsumerState<_ProxyDialog> {
  late String value = widget.initial;
  String? error;
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('元数据代理地址'),
    content: TextFormField(
      initialValue: value,
      onChanged: (v) => value = v,
      decoration: InputDecoration(
        hintText: 'http://127.0.0.1:7890',
        helperText: '留空直连',
        errorText: error,
        errorMaxLines: 3,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          try {
            ref.read(playerPrefsProvider.notifier).setMetadataProxyUrl(value);
            Navigator.pop(context);
          } on FormatException catch (e) {
            setState(() => error = e.message);
          }
        },
        child: const Text('保存'),
      ),
    ],
  );
}
