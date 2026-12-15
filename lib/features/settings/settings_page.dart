import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../player/player_effects_sheet.dart';
import '../../core/manga_reading_mode.dart';
import '../../core/network/bounded_http.dart';
import '../../data/sync/webdav_sync.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../shared/widgets/ad_shield_switch.dart';
import '../../shared/widgets/ambient_canvas.dart';
import '../../shared/widgets/backup_actions.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/gemi_surfaces.dart';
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
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    const appearance = <Widget>[
      GemiSectionHeader('外观与多主题色', padding: EdgeInsets.fromLTRB(4, 6, 4, 10)),
      GemiSectionCard(padding: EdgeInsets.all(16), children: [_Appearance()]),
    ];
    final sourceManagement = <Widget>[
      GemiSectionHeader(
        '片源管理（${sites.length}）',
        subtitle: '零内置源 · 片源与测活结果保存在本机',
        trailing: TextButton.icon(
          onPressed: () => showSourceImportSheet(context),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('导入订阅'),
        ),
      ),
      GemiSectionCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        children: [
          if (sites.length > 5) _SourceHealthSummary(sites),
          if (sites.isNotEmpty) ...[
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: checking ? null : sources.checkAllSources,
                  icon: const Icon(Icons.speed, size: 18),
                  label: const Text('一键全量测活'),
                ),
                if (checking)
                  Text(
                    '${progress.done} / ${progress.total} 源',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
              ],
            ),
            if (checking) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress.done / progress.total,
                  minHeight: 4,
                ),
              ),
            ],
            const SizedBox(height: 6),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '尚未导入任何外部片源或漫画规则。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (sites.length <= 5)
            for (int idx = 0; idx < sites.length; idx++) ...[
              if (idx > 0)
                Divider(
                  height: 1,
                  thickness: 0.6,
                  color: context.gemiColors.glassBorder.withValues(alpha: 0.5),
                ),
              _SourceRowTile(source: sites[idx], sources: sources),
            ],
          if (sites.length > 5)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('管理全部 ${sites.length} 个片源'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showAllSourcesSheet(context),
            ),
        ],
      ),
    ];
    final playback = <Widget>[
      const GemiSectionHeader('播放与网络分流'),
      GemiSectionCard(
        showDividers: true,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Anime4K 超清'),
            subtitle: Text(prefs.anime4kPreset.label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showAnime4kSheet(context),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('弹幕默认偏好'),
            subtitle: Text(
              prefs.danmaku.enabled
                  ? '开启 · 字号 ${prefs.danmaku.fontSize.round()} · 透明度 ${(prefs.danmaku.opacity * 100).round()}%'
                  : '关闭',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDanmakuSheet(context),
          ),
          _ChoiceTile<MangaReadingMode>(
            title: '默认漫画阅读模式',
            value: prefs.mangaReadingMode,
            options: MangaReadingMode.values,
            label: (mode) => mode.label,
            onChanged: ref
                .read(playerPrefsProvider.notifier)
                .setMangaReadingMode,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text('本地 HLS 去广告微代理', style: TextStyle(fontSize: 15.5)),
                    AdShieldSwitch(),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '仅清洗 HLS 清单，分片直连 CDN，启动失败时自动直连',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          _ChoiceTile<int>(
            title: '跳过片头时长',
            subtitle: '播放时点按跳过，0 秒关闭提示',
            value: prefs.skipIntroSeconds,
            options: {0, 30, 60, 90, 120, prefs.skipIntroSeconds}.toList()
              ..sort(),
            label: (seconds) => '$seconds 秒',
            onChanged: ref
                .read(playerPrefsProvider.notifier)
                .setSkipIntroSeconds,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('元数据 / 视频流代理分流'),
            subtitle: const Text('仅元数据与勾选代理的漫画源使用下方代理，视频流直连。'),
            value: prefs.proxySplitEnabled,
            onChanged: ref.read(playerPrefsProvider.notifier).toggleProxySplit,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('元数据代理地址'),
            subtitle: Text(
              prefs.metadataProxyUrl.isEmpty ? '留空直连' : prefs.metadataProxyUrl,
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _ProxyDialog(prefs.metadataProxyUrl),
            ),
          ),
        ],
      ),
    ];
    final lab = <Widget>[
      const GemiSectionHeader('实验室与演示'),
      GemiSectionCard(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.science_outlined,
              color: context.gemiColors.readableAccent,
            ),
            title: const Text('播放器交互预览'),
            subtitle: const Text('波浪进度、长按倍速与错误恢复'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/player'),
          ),
        ],
      ),
    ];
    const data = <Widget>[
      GemiSectionHeader('元数据增强'),
      GemiSectionCard(children: [_TmdbTile()]),
      GemiSectionHeader('数据备份与同步'),
      GemiSectionCard(
        showDividers: true,
        padding: EdgeInsets.fromLTRB(16, 8, 16, 14),
        children: [
          _WebDavTile(),
          Padding(
            padding: EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '本地 JSON 备份与跨端同步',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 4),
                Text('通过剪贴板转移偏好、片源、收藏和历史。', style: TextStyle(fontSize: 13)),
                SizedBox(height: 12),
                BackupActions(),
              ],
            ),
          ),
        ],
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool twoColumns = constraints.maxWidth >= 1040;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: twoColumns ? 1180 : 760),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                kGemiNekoHeaderHeight + 8,
                18,
                wide ? 32 : 124,
              ),
              children: twoColumns
                  ? [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [...appearance, ...data],
                            ),
                          ),
                          const SizedBox(width: 22),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ...sourceManagement,
                                ...playback,
                                ...lab,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ]
                  : [
                      ...appearance,
                      ...sourceManagement,
                      ...playback,
                      ...data,
                      ...lab,
                    ],
            ),
          ),
        );
      },
    );
  }
}

class _SourceHealthSummary extends StatelessWidget {
  const _SourceHealthSummary(this.sites);
  final List<ManagedSource> sites;

  @override
  Widget build(BuildContext context) {
    final available = sites.where((s) => s.lastStatus == 'OK');
    final latencies = available
        .map((s) => s.lastLatencyMs)
        .whereType<int>()
        .toList();
    final String average = latencies.isEmpty
        ? '—'
        : '${(latencies.reduce((a, b) => a + b) / latencies.length).round()}ms';
    final int checked = sites.where((s) => s.lastStatus.isNotEmpty).length;
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: context.gemiColors.subtleSurface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('片源健康概览', style: text.titleSmall),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text('共 ${sites.length} 个'),
              Text('已启用 ${sites.where((s) => s.enabled).length}'),
              Text('漫画源 ${sites.where((s) => s.site.isManga).length}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            checked == 0
                ? '尚未测活'
                : '最近测活可用 ${available.length} / $checked · 平均延迟 $average',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ChoiceTile<T extends Object> extends StatelessWidget {
  const _ChoiceTile({
    required this.title,
    this.subtitle,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final T value;
  final List<T> options;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  Future<void> _choose(BuildContext context) async {
    final T? next = await showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final option in options)
              ListTile(
                shape: const StadiumBorder(),
                selected: option == value,
                selectedTileColor: context.gemiColors.subtleSurface,
                selectedColor: context.gemiColors.readableAccent,
                title: Text(label(option)),
                trailing: option == value
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (context.mounted && next != null && next != value) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _choose(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: ShapeDecoration(
                    color: context.gemiColors.subtleSurface,
                    shape: const StadiumBorder(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label(value),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.expand_more_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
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
    Future<void> chooseColor(BuildContext context) async {
      final Offset origin = _center(context);
      final Color? color = await showDialog<Color>(
        context: context,
        builder: (context) =>
            _HexDialog(config.effectiveSeedColor(activeChannel: channel)),
      );
      if (context.mounted && color != null) {
        controller.selectCustomColor(color, waveOrigin: origin);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ThemeMiniPreview(config: config, onChoose: chooseColor),
        const SizedBox(height: 14),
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
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: <Color>[
                                      preset.seedColor,
                                      GemiNekoTheme.swatchSecondaryColor(
                                        preset,
                                      ),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    active ? 15 : 24,
                                  ),
                                  border: active
                                      ? Border.all(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurface.withValues(
                                            alpha: 0.45,
                                          ),
                                          width: 1.5,
                                        )
                                      : null,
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
            onTap: () => chooseColor(context),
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
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Text('背景风格', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  config.surfaceMode == GemiNekoSurfaceMode.oledBlack
                      ? 'OLED 纯黑下保持纯粹黑底'
                      : '纯代码渲染，零外图开销',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        SpringSegments(
          labels: [
            for (final GemiNekoBackgroundStyle style
                in GemiNekoBackgroundStyle.values)
              style.label,
          ],
          index: config.backgroundStyle.index,
          onChanged: (int i) =>
              controller.setBackgroundStyle(GemiNekoBackgroundStyle.values[i]),
        ),
        const SizedBox(height: 4),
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
            config.surfaceMode == GemiNekoSurfaceMode.oledBlack
                ? 'OLED 已停用'
                : config.reducedTransparency
                ? '已停用'
                : '${(config.glassIntensity * 100).round()}%',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          subtitle: Slider(
            value: config.glassIntensity.clamp(0.0, 1.0),
            onChanged:
                config.reducedTransparency ||
                    config.surfaceMode == GemiNekoSurfaceMode.oledBlack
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
  const _HexDialog(this.initial);
  final Color initial;
  @override
  State<_HexDialog> createState() => _HexDialogState();
}

class _HexDialogState extends State<_HexDialog> {
  static String _hex(Color color) => (color.toARGB32() & 0xFFFFFF)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  late String hex = _hex(widget.initial);
  late HSLColor _hsl = HSLColor.fromColor(widget.initial);
  late final TextEditingController _controller = TextEditingController(
    text: '#$hex',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyHsl(HSLColor next) {
    final String h = _hex(next.toColor());
    setState(() {
      _hsl = next;
      hex = h;
      _controller.value = TextEditingValue(
        text: '#$h',
        selection: TextSelection.collapsed(offset: h.length + 1),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final Color? color = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
        ? Color(int.parse('ff$hex', radix: 16))
        : null;
    final Color preview = color ?? _hsl.toColor();
    return AlertDialog(
      scrollable: true,
      title: const Text('自定义主题色'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 44,
              decoration: BoxDecoration(
                color: preview,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Text(
                '#${_hex(preview)}',
                style: TextStyle(
                  color: GemiNekoTheme.contrastForeground(preview),
                  fontWeight: FontWeight.w800,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _ColorTrack(
              label: '色相',
              colors: [
                for (int i = 0; i <= 6; i++)
                  HSLColor.fromAHSL(1, i * 60.0, 1, .5).toColor(),
              ],
              value: _hsl.hue / 360,
              onChanged: (v) => _applyHsl(_hsl.withHue(v * 360)),
            ),
            _ColorTrack(
              label: '饱和度',
              colors: [
                _hsl.withSaturation(0).toColor(),
                _hsl.withSaturation(1).toColor(),
              ],
              value: _hsl.saturation,
              onChanged: (v) => _applyHsl(_hsl.withSaturation(v)),
            ),
            _ColorTrack(
              label: '明度',
              colors: [
                Colors.black,
                _hsl.withLightness(.5).toColor(),
                Colors.white,
              ],
              value: _hsl.lightness,
              onChanged: (v) => _applyHsl(_hsl.withLightness(v)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '#38BDF8',
                errorText: hex.isNotEmpty && color == null
                    ? '请输入六位十六进制颜色'
                    : null,
                suffixIcon: Icon(Icons.circle, color: color),
              ),
              onChanged: (String value) {
                final String cleaned = value.trim().replaceFirst(
                  RegExp(r'^#'),
                  '',
                );
                setState(() {
                  hex = cleaned;
                  if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(cleaned)) {
                    _hsl = HSLColor.fromColor(
                      Color(int.parse('ff$cleaned', radix: 16)),
                    );
                  }
                });
              },
            ),
          ],
        ),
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

class _ColorTrack extends StatelessWidget {
  const _ColorTrack({
    required this.label,
    required this.colors,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<Color> colors;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 12,
              right: 12,
              height: 12,
              child: DecoratedBox(
                key: ValueKey('color-track-$label'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            Semantics(
              label: label,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 0,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 9,
                    elevation: 4,
                  ),
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  value: value,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemeMiniPreview extends StatelessWidget {
  const _ThemeMiniPreview({required this.config, required this.onChoose});
  final GemiNekoThemeConfig config;
  final ValueChanged<BuildContext> onChoose;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isOled = config.surfaceMode == GemiNekoSurfaceMode.oledBlack;
    final String styleLabel = isOled ? '纯黑' : config.backgroundStyle.label;
    return ClipRRect(
      key: const Key('theme-mini-preview'),
      borderRadius: BorderRadius.circular(18),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: gemi.glassBorder.withValues(alpha: 0.78),
            width: 0.85,
          ),
        ),
        child: GemiAmbientBackground(
          config: config,
          compact: true,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '实时主题预览 · ${config.surfaceMode.label} · $styleLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Flexible(
                      child: GlassPanel(
                        elevated: true,
                        radius: 22,
                        rimStrength: .55 + .45 * config.glassIntensity,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.blur_on_rounded, size: 18),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  isOled
                                      ? 'OLED 纯黑 · 实色节能'
                                      : config.reducedTransparency
                                      ? '已降低透明效果'
                                      : '玻璃 ${(config.glassIntensity * 100).round()}%',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Builder(
                      builder: (context) => FilledButton.icon(
                        onPressed: () => onChoose(context),
                        icon: const Icon(Icons.palette_outlined, size: 18),
                        label: const Text('取色'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceRowTile extends StatelessWidget {
  const _SourceRowTile({required this.source, required this.sources});

  final ManagedSource source;
  final ImportedSourcesController sources;

  @override
  Widget build(BuildContext context) {
    return ListTile(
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
            '${source.site.isManga
                ? '漫画源'
                : source.site.isKazumi
                ? 'Kazumi'
                : 'MacCMS'} · ${source.site.sourceKey}',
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
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: source.enabled,
            onChanged: (_) => sources.toggleEnabled(source.site.sourceKey),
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
    );
  }
}

Future<void> _showAllSourcesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) => const _AllSourcesSheet(),
    );

class _AllSourcesSheet extends ConsumerStatefulWidget {
  const _AllSourcesSheet();

  @override
  ConsumerState<_AllSourcesSheet> createState() => _AllSourcesSheetState();
}

class _AllSourcesSheetState extends ConsumerState<_AllSourcesSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> all = ref.watch(importedSourcesProvider);
    final ImportedSourcesController sources = ref.read(
      importedSourcesProvider.notifier,
    );
    final String kw = _filter.trim().toLowerCase();
    final List<ManagedSource> visible = kw.isEmpty
        ? all
        : all
              .where(
                (s) =>
                    s.site.name.toLowerCase().contains(kw) ||
                    s.site.sourceKey.toLowerCase().contains(kw),
              )
              .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '全部片源（${all.length}）',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('完成'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                decoration: const InputDecoration(
                  hintText: '筛选片源名称或标识…',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
                onChanged: (String v) => setState(() => _filter = v),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, int i) =>
                      _SourceRowTile(source: visible[i], sources: sources),
                ),
              ),
            ],
          ),
        ),
      ),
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

class _TmdbTile extends ConsumerWidget {
  const _TmdbTile();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final secrets = ref.watch(secretsProvider);
    final key = secrets.value?.tmdbApiKey ?? '';
    final suffix = key.length > 4 ? key.substring(key.length - 4) : '';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('TMDB 元数据 Key（可选）'),
      subtitle: Text(
        secrets.hasError
            ? '读取失败，请重试'
            : key.isEmpty
            ? '未配置'
            : '已配置（••••$suffix）',
      ),
      trailing: const Icon(Icons.key_outlined),
      onTap: () async {
        if (secrets.hasError) {
          ref.invalidate(secretsProvider);
          return;
        }
        String value = '';
        String? inputError;
        final result = await showDialog<String>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              scrollable: true,
              title: const Text('TMDB 元数据增强'),
              content: TextField(
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'v3 API Key 或 v4 Bearer Token',
                  helperText: '仅保存在本机，开启后会向 TMDB 查询片名',
                  helperMaxLines: 2,
                  errorText: inputError,
                  errorMaxLines: 3,
                ),
                onChanged: (v) {
                  value = v.trim();
                  if (inputError != null) {
                    setDialogState(() => inputError = null);
                  }
                },
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('清除'),
                ),
                FilledButton(
                  onPressed: () {
                    try {
                      TmdbClient.classifyCredential(value);
                      Navigator.pop(context, value);
                    } on FormatException catch (e) {
                      setDialogState(() => inputError = e.message);
                    }
                  },
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
        );
        if (result == null || !context.mounted) return;
        final db = ref.read(appDatabaseProvider);
        try {
          await db.enqueue(() => LocalSecrets.update(db, tmdbApiKey: result));
          if (context.mounted) ref.invalidate(secretsProvider);
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('凭据保存失败，请重试')));
          }
        }
      },
    );
  }
}

class _WebDavTile extends ConsumerWidget {
  const _WebDavTile();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(webDavSettingsProvider);
    final secrets = ref.watch(secretsProvider);
    final settings = current.value;
    final bool ready =
        !current.isLoading &&
        !current.hasError &&
        !secrets.isLoading &&
        !secrets.hasError &&
        settings != null;
    final last = settings?.lastSyncAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('WebDAV 跨端同步'),
          subtitle: Text(
            current.hasError || secrets.hasError
                ? '配置读取失败，点击重试'
                : current.isLoading || secrets.isLoading
                ? '正在读取本机配置…'
                : last != null
                ? '上次同步 ${DateTime.fromMillisecondsSinceEpoch(last).toString().substring(0, 16)}\n${settings!.lastSyncMessage}'
                : settings?.serverUrl.isNotEmpty == true
                ? '已配置 · 尚未同步'
                : '配置服务器与远端目录',
          ),
          trailing: const Icon(Icons.cloud_sync_outlined),
          onTap: current.hasError || secrets.hasError
              ? () {
                  ref.invalidate(webDavSettingsProvider);
                  ref.invalidate(secretsProvider);
                }
              : !ready
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (_) => _WebDavDialog(settings),
                  barrierDismissible: false,
                ),
        ),
        if (settings != null && settings.serverUrl.isNotEmpty)
          Wrap(
            spacing: 12,
            children: [
              for (final sync in [false, true])
                OutlinedButton(
                  onPressed: !ready
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => _DavOperation(sync),
                        ),
                  child: Text(sync ? '立即同步' : '测试连接'),
                ),
            ],
          ),
      ],
    );
  }
}

class _WebDavDialog extends ConsumerStatefulWidget {
  const _WebDavDialog(this.settings);
  final WebDavSettings settings;
  @override
  ConsumerState<_WebDavDialog> createState() => _WebDavDialogState();
}

class _WebDavDialogState extends ConsumerState<_WebDavDialog> {
  late String server = widget.settings.serverUrl,
      username = widget.settings.username,
      path = widget.settings.remoteDir;
  late bool preserve = widget.settings.preserveLocalSurfaceMode;
  String password = '';
  String? error;
  bool busy = false;
  Future<void> save() async {
    setState(() => busy = true);
    try {
      final same =
          server == widget.settings.serverUrl &&
          username == widget.settings.username;
      if (!same && password.isEmpty) throw const FormatException('请输入新服务器的密码');
      final keep = same && path == widget.settings.remoteDir;
      final settings = WebDavSettings(
        serverUrl: server,
        username: username,
        remoteDir: path,
        preserveLocalSurfaceMode: preserve,
        lastSyncAt: keep ? widget.settings.lastSyncAt : null,
        lastSyncMessage: keep ? widget.settings.lastSyncMessage : '',
      );
      settings.validate();
      final db = ref.read(appDatabaseProvider);
      await db.enqueue(
        () => db.transaction(() async {
          await settings.save(db);
          if (password.isNotEmpty) {
            await LocalSecrets.update(db, webDavPassword: password);
          }
        }),
      );
      if (!mounted) return;
      ref.invalidate(webDavSettingsProvider);
      ref.invalidate(secretsProvider);
      Navigator.pop(context);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = '保存失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clearConfig() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = ref.read(appDatabaseProvider);
      await db.enqueue(() => WebDavSettings.clearAll(db));
      if (!mounted) return;
      ref.invalidate(webDavSettingsProvider);
      ref.invalidate(secretsProvider);
      Navigator.pop(context);
    } catch (_) {
      error = '移除失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: const Text('配置 WebDAV'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              initialValue: server,
              decoration: const InputDecoration(labelText: '服务器地址'),
              onChanged: (v) => server = v.trim(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: username,
              decoration: const InputDecoration(labelText: '用户名'),
              onChanged: (v) => username = v.trim(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: '密码',
                helperText: widget.settings.serverUrl.isEmpty
                    ? null
                    : '同一账号留空保留原密码',
              ),
              onChanged: (v) => password = v,
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: path,
              decoration: const InputDecoration(labelText: '远端目录'),
              onChanged: (v) => path = v.trim(),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('保留本机画布基底'),
              value: preserve,
              onChanged: (v) => setState(() => preserve = v),
            ),
            const SizedBox(height: 6),
            Text(
              '远端文件包含片源地址、收藏和历史。请使用可信 HTTPS 服务，HTTP 会明文传输凭据。',
              style: Theme.of(context).textTheme.bodySmall,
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
        if (widget.settings.serverUrl.isNotEmpty)
          TextButton(
            onPressed: busy ? null : clearConfig,
            child: const Text('移除配置'),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: busy ? null : save, child: const Text('保存')),
      ],
    ),
  );
}

class _DavOperation extends ConsumerStatefulWidget {
  const _DavOperation(this.sync);
  final bool sync;
  @override
  ConsumerState<_DavOperation> createState() => _DavOperationState();
}

class _DavOperationState extends ConsumerState<_DavOperation> {
  String? message;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    Future.microtask(run);
  }

  Future<void> run() async {
    if (!mounted) return;
    setState(() {
      message = null;
      failed = false;
    });
    final db = ref.read(appDatabaseProvider);
    try {
      final dio = ref.read(webDavDioProvider);
      // 从同一数据库队列快照原子读取服务器地址与密码，杜绝换服刷新期间把新密码发给旧服务器。
      final WebDavCredentials creds = await db.enqueue(
        () => WebDavSettings.readWithPassword(db),
      );
      if (!mounted) return;
      if (creds.settings.serverUrl.isEmpty) {
        throw const FormatException('尚未配置 WebDAV 服务器');
      }
      final client = WebDavClient(
        dio: dio,
        settings: creds.settings,
        password: creds.password,
      );
      if (widget.sync) {
        ref.read(importedSourcesProvider.notifier).cancelChecks();
        try {
          message = await client.sync(db);
        } on NetworkFailure catch (e) {
          await db.enqueue(
            () => creds.settings.saveSyncResultIfCurrent(db, e.message),
          );
          rethrow;
        } on FormatException catch (e) {
          await db.enqueue(
            () => creds.settings.saveSyncResultIfCurrent(db, e.message),
          );
          rethrow;
        } finally {
          if (mounted) {
            ref.invalidate(webDavSettingsProvider);
            ref.invalidate(localDataProvider);
            await ref.read(localDataProvider.future);
          }
        }
      } else {
        message = await client.testConnection();
      }
    } catch (e) {
      failed = true;
      message = e is NetworkFailure
          ? e.message
          : e is FormatException
          ? e.message
          : '本地读写失败，请重试';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: message != null,
    child: AlertDialog(
      title: Text(widget.sync ? 'WebDAV 同步' : 'WebDAV 连接测试'),
      content: message == null
          ? const LinearProgressIndicator()
          : Text(message!),
      actions: message == null
          ? null
          : [
              if (failed) TextButton(onPressed: run, child: const Text('重试')),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('完成'),
              ),
            ],
    ),
  );
}
