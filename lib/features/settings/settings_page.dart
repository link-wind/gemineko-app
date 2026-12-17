import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'update_panel.dart';
import '../player/player_effects_sheet.dart';
import '../../core/manga_reading_mode.dart';
import '../../core/network/bounded_http.dart';
import '../../data/sync/webdav_sync.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../protocols/repository/rule_repository.dart';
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
    final List<RuleRepository> repositories = ref.watch(
      ruleRepositoriesProvider,
    );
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
          icon: const Icon(FLucideIcons.plus, size: 16),
          label: const Text('导入订阅'),
        ),
      ),
      GemiSectionCard(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        children: [
          GemiSettingsTile(
            icon: FLucideIcons.store,
            title: '规则仓库',
            subtitle: repositories.isEmpty
                ? '添加 Kazumi 索引或订阅链接，按需安装与检测更新'
                : '已配 ${repositories.length} 个仓库 · 在线浏览安装与一键更新',
            detail: repositories.isEmpty ? '未配置' : '${repositories.length} 个',
            onTap: () => context.push('/repositories'),
          ),
          Divider(
            height: 1,
            thickness: 0.55,
            color: context.gemiColors.glassBorder,
          ),
          const SizedBox(height: 8),
          if (sites.length > 5) _SourceHealthSummary(sites),
          if (sites.isNotEmpty) ...[
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: checking ? null : sources.checkAllSources,
                  icon: const Icon(FLucideIcons.gauge, size: 16),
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
                  thickness: 0.55,
                  color: context.gemiColors.glassBorder,
                ),
              _SourceRowTile(source: sites[idx], sources: sources),
            ],
          if (sites.length > 5)
            GemiSettingsTile(
              icon: FLucideIcons.layers,
              title: '管理全部 ${sites.length} 个片源',
              onTap: () => _showAllSourcesSheet(context),
            ),
        ],
      ),
    ];
    final playback = <Widget>[
      const GemiSectionHeader('播放与网络分流'),
      GemiSectionCard(
        showDividers: true,
        dividerIndent: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          GemiSettingsTile(
            icon: FLucideIcons.sparkles,
            title: 'Anime4K 超清',
            detail: prefs.anime4kPreset.label,
            onTap: () => showAnime4kSheet(context),
          ),
          GemiSettingsTile(
            icon: FLucideIcons.messageSquareText,
            title: '弹幕默认偏好',
            subtitle: prefs.danmaku.enabled
                ? '开启 · 字号 ${prefs.danmaku.fontSize.round()} · 透明度 ${(prefs.danmaku.opacity * 100).round()}%'
                : '关闭',
            onTap: () => showDanmakuSheet(context),
          ),
          _ChoiceTile<MangaReadingMode>(
            icon: FLucideIcons.bookOpen,
            title: '默认漫画阅读模式',
            value: prefs.mangaReadingMode,
            options: MangaReadingMode.values,
            label: (mode) => mode.label,
            onChanged: ref
                .read(playerPrefsProvider.notifier)
                .setMangaReadingMode,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: GemiIconBadge(FLucideIcons.shieldCheck),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            '本地 HLS 去广告微代理',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          const AdShieldSwitch(),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '仅清洗 HLS 清单，分片直连 CDN，启动失败时自动直连',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: context.gemiColors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _ChoiceTile<int>(
            icon: FLucideIcons.fastForward,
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
          GemiSwitchTile(
            icon: FLucideIcons.split,
            title: '元数据 / 视频流代理分流',
            subtitle: '仅应用更新、元数据、勾选代理的漫画源与规则仓库使用下方代理，代理失效自动直连重试，视频流始终直连。',
            value: prefs.proxySplitEnabled,
            onChanged: ref.read(playerPrefsProvider.notifier).toggleProxySplit,
          ),
          GemiSettingsTile(
            icon: FLucideIcons.globe,
            title: '元数据代理地址',
            subtitle: prefs.metadataProxyUrl.isEmpty
                ? '留空直连'
                : prefs.metadataProxyUrl,
            trailing: Icon(
              FLucideIcons.pencil,
              size: 15,
              color: context.gemiColors.mutedText,
            ),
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          GemiSettingsTile(
            icon: FLucideIcons.flaskConical,
            title: '播放器交互预览',
            subtitle: '进度拖动、长按倍速与错误恢复',
            onTap: () => context.push('/player'),
          ),
        ],
      ),
    ];
    const data = <Widget>[
      GemiSectionHeader('应用更新'),
      GemiSectionCard(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        showDividers: true,
        children: [UpdatePanel(), _UpdatePreferences()],
      ),
      GemiSectionHeader('元数据增强'),
      GemiSectionCard(
        showDividers: true,
        dividerIndent: 40,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _TmdbTile(),
          _MetadataRelayTile(),
          _TmdbMirrorTile(),
          _BangumiMirrorTile(),
        ],
      ),
      GemiSectionHeader('数据备份与同步'),
      GemiSectionCard(
        showDividers: true,
        padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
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
                Text('导出或导入 .json 配置文件，也支持剪贴板转移偏好、片源、规则仓库、收藏和历史。', style: TextStyle(fontSize: 13)),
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
        borderRadius: BorderRadius.circular(12),
        color: context.gemiColors.subtleSurface,
        border: Border.all(
          color: context.gemiColors.glassBorder,
          width: 0.55,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('片源健康概览', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text(
                '共 ${sites.length} 个',
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '已启用 ${sites.where((s) => s.enabled).length}',
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '漫画源 ${sites.where((s) => s.site.isManga).length}',
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            checked == 0
                ? '尚未测活'
                : '最近测活可用 ${available.length} / $checked · 平均延迟 $average',
            style: text.bodySmall?.copyWith(
              color: context.gemiColors.mutedText,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceTile<T extends Object> extends StatelessWidget {
  const _ChoiceTile({
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
  });

  final IconData? icon;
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            for (final option in options)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                selected: option == value,
                selectedTileColor: context.gemiColors.subtleSurface,
                selectedColor: context.gemiColors.readableAccent,
                title: Text(label(option)),
                trailing: option == value
                    ? const Icon(FLucideIcons.check, size: 16)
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
    return GemiSettingsTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      detail: label(value),
      trailing: Icon(
        FLucideIcons.chevronsUpDown,
        size: 14,
        color: context.gemiColors.mutedText,
      ),
      onTap: () => _choose(context),
    );
  }
}

class _Appearance extends ConsumerWidget {
  const _Appearance();
  static const double swatchSize = 40;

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
    final Brightness platformBrightness =
        MediaQuery.platformBrightnessOf(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    Future<void> chooseColor(BuildContext context) async {
      final Offset origin = _center(context);
      final Color? color = await showDialog<Color>(
        context: context,
        builder: (context) => _HexDialog(
          config.effectiveSeedColor(
            activeChannel: channel,
            platformBrightness: platformBrightness,
          ),
        ),
      );
      if (context.mounted && color != null) {
        controller.selectCustomColor(color, waveOrigin: origin);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ThemeMiniPreview(config: config, onChoose: chooseColor),
        const SizedBox(height: 16),
        Text('外观模式', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SpringSegments(
          labels: [
            for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values)
              mode.label,
          ],
          index: config.surfaceMode.index,
          onChanged: (int i) =>
              controller.setSurfaceMode(GemiNekoSurfaceMode.values[i]),
        ),
        const SizedBox(height: 16),
        Text('主题强调色', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 10),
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
                    final Color swatchColor = preset.isMonochrome
                        ? (isDark
                              ? const Color(0xFFF4F4F6)
                              : const Color(0xFF18181B))
                        : preset.seedColor;
                    return Semantics(
                      selected: active,
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => controller.selectPreset(
                          preset.id,
                          waveOrigin: _swatchCenter(context),
                        ),
                        child: SizedBox(
                          width: 72,
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: GemiNekoMotion.fast,
                                curve: GemiNekoMotion.smoothOut,
                                key: ValueKey(preset.id),
                                width: swatchSize,
                                height: swatchSize,
                                decoration: BoxDecoration(
                                  color: swatchColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: active
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                        : context.gemiColors.glassBorder,
                                    width: active ? 2.0 : 0.8,
                                  ),
                                ),
                                child: active
                                    ? Icon(
                                        FLucideIcons.check,
                                        size: 18,
                                        color: GemiNekoTheme.contrastForeground(
                                          swatchColor,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                preset.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
        const SizedBox(height: 8),
        Divider(height: 1, thickness: 0.55, color: context.gemiColors.glassBorder),
        Builder(
          builder: (context) => GemiSettingsTile(
            leading: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7.5),
                color: context.gemiColors.accent,
                border: Border.all(
                  color: context.gemiColors.glassBorder,
                  width: 0.7,
                ),
              ),
            ),
            title: '自定义主题色',
            subtitle: '当前使用${config.activeColorName(activeChannel: channel)}',
            trailing: Icon(
              FLucideIcons.pipette,
              size: 16,
              color: context.gemiColors.mutedText,
            ),
            onTap: () => chooseColor(context),
          ),
        ),
        Divider(
          height: 1,
          thickness: 0.55,
          indent: 40,
          color: context.gemiColors.glassBorder,
        ),
        GemiSwitchTile(
          icon: FLucideIcons.sparkles,
          title: '按频道自动切换强调色',
          value: config.followChannelAccent,
          onChanged: controller.toggleFollowChannelAccent,
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Text('控制层材质', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  config.surfaceMode == GemiNekoSurfaceMode.oledBlack
                      ? 'OLED 纯黑下保持实色节能'
                      : '仅悬浮导航与播放器控制层生效',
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
            for (final GemiNekoGlassStyle style in GemiNekoGlassStyle.values)
              style.label,
          ],
          index: config.glassStyle.index,
          onChanged: (int i) =>
              controller.setGlassStyle(GemiNekoGlassStyle.values[i]),
        ),
        const SizedBox(height: 8),
        GemiSwitchTile(
          icon: FLucideIcons.sunMedium,
          title: '封面动态氛围光',
          subtitle: '发现页 Hero 与详情页顶部随封面主色柔和漫反射',
          value: config.coverAmbientEnabled,
          onChanged: controller.toggleCoverAmbient,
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
                suffixIcon: color == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.all(12),
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: color,
                            border: Border.all(
                              color: context.gemiColors.glassBorder,
                              width: 0.7,
                            ),
                          ),
                        ),
                      ),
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
    final GemiNekoSurfaceMode resolved = config.surfaceMode.resolve(
      Theme.of(context).brightness,
    );
    final bool isOled = gemi.isOled;
    final String surfaceLabel = config.surfaceMode == GemiNekoSurfaceMode.system
        ? '跟随系统（${resolved.label}）'
        : config.surfaceMode.label;
    final String glassLabel = isOled ? '实色节能' : config.glassStyle.label;
    final IconData glassIcon = isOled || config.glassStyle == GemiNekoGlassStyle.solid
        ? FLucideIcons.shieldCheck
        : config.glassStyle == GemiNekoGlassStyle.frosted
        ? FLucideIcons.layers
        : FLucideIcons.sparkles;

    return ClipRRect(
      key: const Key('theme-mini-preview'),
      borderRadius: BorderRadius.circular(14),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: gemi.glassBorder,
            width: 0.7,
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
                  '实时主题预览 · $surfaceLabel · $glassLabel',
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
                        radius: 14,
                        rimStrength: config.glassStyle == GemiNekoGlassStyle.liquid
                            ? 1.0
                            : 0.72,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(glassIcon, size: 16),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  isOled
                                      ? 'OLED 纯黑 · 实色节能'
                                      : config.glassStyle.label,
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
                        icon: const Icon(FLucideIcons.palette, size: 16),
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
          FSwitch(
            value: source.enabled,
            semanticsLabel: '启用 ${source.site.name}',
            onChange: (_) => sources.toggleEnabled(source.site.sourceKey),
          ),
          const SizedBox(width: 4),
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
            icon: const Icon(FLucideIcons.trash2, size: 17),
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
      constraints: const BoxConstraints(maxWidth: 560),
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
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final double availableHeight =
        (MediaQuery.sizeOf(context).height - keyboard).clamp(220.0, 2000.0);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SizedBox(
          height: availableHeight * 0.78,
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
                    prefixIcon: Icon(FLucideIcons.search, size: 16),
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
    return GemiSettingsTile(
      icon: FLucideIcons.clapperboard,
      title: 'TMDB 元数据 Key（可选）',
      subtitle: secrets.hasError
          ? '读取失败，请重试'
          : key.isEmpty
          ? '未配置'
          : '已配置（••••$suffix）',
      trailing: Icon(
        FLucideIcons.keyRound,
        size: 16,
        color: context.gemiColors.mutedText,
      ),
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

class _MetadataRelayTile extends ConsumerWidget {
  const _MetadataRelayTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String relay = ref.watch(
      playerPrefsProvider.select(
        (PlayerAndNetworkPrefs p) => p.metadataRelayUrl,
      ),
    );
    return GemiSettingsTile(
      icon: FLucideIcons.server,
      title: '统一元数据中转服务器（可选）',
      subtitle: relay.isEmpty
          ? '留空按各服务默认策略；填写后统一中转 TMDB / Bangumi / 豆瓣'
          : '$relay · 统一中转 TMDB / Bangumi / 豆瓣接口与封面',
      trailing: Icon(
        FLucideIcons.pencil,
        size: 15,
        color: context.gemiColors.mutedText,
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _MirrorBaseUrlDialog(
          title: '统一元数据中转服务器',
          initial: relay,
          hintText: 'https://meta.example.com',
          helperText:
              '填写单个自建反代根地址即可统一中转全部元数据与封面（按路径分流：/3、/t/p → TMDB；/calendar、/v0、/pic、/r、/img → Bangumi；/j/search_subjects、/douban-img/<host> → 豆瓣）。留空恢复默认。',
          onSave: (String v) =>
              ref.read(playerPrefsProvider.notifier).setMetadataRelayUrl(v),
        ),
      ),
    );
  }
}

class _TmdbMirrorTile extends ConsumerWidget {
  const _TmdbMirrorTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String mirror = ref.watch(
      playerPrefsProvider.select((PlayerAndNetworkPrefs p) => p.tmdbMirrorUrl),
    );
    final String relay = ref.watch(
      playerPrefsProvider.select(
        (PlayerAndNetworkPrefs p) => p.metadataRelayUrl,
      ),
    );
    final String subtitle = mirror.isNotEmpty
        ? '$mirror · 接口与海报直连免梯子'
        : relay.isNotEmpty
        ? '已继承统一中转（$relay），点击可单独覆写'
        : '默认官方地址（走元数据代理，失败自动直连）';
    return GemiSettingsTile(
      icon: FLucideIcons.route,
      title: 'TMDB 镜像反代地址（可选）',
      subtitle: subtitle,
      trailing: Icon(
        FLucideIcons.pencil,
        size: 15,
        color: context.gemiColors.mutedText,
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _MirrorBaseUrlDialog(
          title: 'TMDB 镜像反代地址',
          initial: mirror,
          hintText: 'https://tmdb.example.com',
          helperText: '填入自建反代根地址（勿加 /3 或 /t/p 后缀），留空恢复继承统一中转或官方地址。',
          onSave: (String v) =>
              ref.read(playerPrefsProvider.notifier).setTmdbMirrorUrl(v),
        ),
      ),
    );
  }
}

class _BangumiMirrorTile extends ConsumerWidget {
  const _BangumiMirrorTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String mirror = ref.watch(
      playerPrefsProvider.select(
        (PlayerAndNetworkPrefs p) => p.bangumiMirrorUrl,
      ),
    );
    final String relay = ref.watch(
      playerPrefsProvider.select(
        (PlayerAndNetworkPrefs p) => p.metadataRelayUrl,
      ),
    );
    final String subtitle = mirror.isNotEmpty
        ? '$mirror · 时刻表、片库与封面直连免梯子'
        : relay.isNotEmpty
        ? '已继承统一中转（$relay），点击可单独覆写'
        : '默认官方地址（走元数据代理，失败自动直连）';
    return GemiSettingsTile(
      icon: FLucideIcons.sparkles,
      title: 'Bangumi 镜像反代地址（可选）',
      subtitle: subtitle,
      trailing: Icon(
        FLucideIcons.pencil,
        size: 15,
        color: context.gemiColors.mutedText,
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _MirrorBaseUrlDialog(
          title: 'Bangumi 镜像反代地址',
          initial: mirror,
          hintText: 'https://bgm.example.com',
          helperText:
              '填入自建反代根地址（勿加 /calendar 或 /v0 后缀），留空恢复继承统一中转或官方地址。',
          onSave: (String v) =>
              ref.read(playerPrefsProvider.notifier).setBangumiMirrorUrl(v),
        ),
      ),
    );
  }
}

class _UpdatePreferences extends ConsumerWidget {
  const _UpdatePreferences();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(playerPrefsProvider);
    final controller = ref.read(playerPrefsProvider.notifier);
    final busy = ref.watch(appUpdateProvider.select((s) => s.busy));
    return Column(
      children: [
        GemiSwitchTile(
          icon: FLucideIcons.refreshCw,
          title: '启动时静默检查更新',
          subtitle: '每 24 小时最多检查一次，下载前会征求确认',
          value: prefs.autoCheckUpdates,
          onChanged: controller.setAutoCheckUpdates,
        ),
        GemiSettingsTile(
          icon: FLucideIcons.globe,
          title: '更新镜像反代地址（可选）',
          subtitle: prefs.updateMirrorBaseUrl.isEmpty
              ? '默认使用 GitHub'
              : prefs.updateMirrorBaseUrl,
          enabled: !busy,
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => _MirrorBaseUrlDialog(
              title: '更新镜像反代地址',
              initial: prefs.updateMirrorBaseUrl,
              hintText: '留空恢复 GitHub',
              helperText: '镜像按原路径提供发布信息、安装包和校验清单。请仅使用可信的 HTTPS 镜像。',
              onSave: controller.setUpdateMirrorBaseUrl,
            ),
          ),
        ),
      ],
    );
  }
}

class _MirrorBaseUrlDialog extends StatefulWidget {
  const _MirrorBaseUrlDialog({
    required this.title,
    required this.initial,
    required this.hintText,
    required this.helperText,
    required this.onSave,
  });

  final String title;
  final String initial;
  final String hintText;
  final String helperText;
  final void Function(String value) onSave;

  @override
  State<_MirrorBaseUrlDialog> createState() => _MirrorBaseUrlDialogState();
}

class _MirrorBaseUrlDialogState extends State<_MirrorBaseUrlDialog> {
  late String value = widget.initial;
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: SizedBox(
      width: 400,
      child: TextFormField(
        initialValue: value,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        onChanged: (String v) {
          value = v;
          if (error != null) setState(() => error = null);
        },
        decoration: InputDecoration(
          hintText: widget.hintText,
          helperText: widget.helperText,
          helperMaxLines: 3,
          errorText: error,
          errorMaxLines: 3,
        ),
      ),
    ),
    actions: [
      if (widget.initial.isNotEmpty)
        TextButton(
          onPressed: () {
            widget.onSave('');
            Navigator.pop(context);
          },
          child: const Text('恢复默认'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          try {
            widget.onSave(value);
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
        GemiSettingsTile(
          icon: FLucideIcons.cloud,
          title: 'WebDAV 跨端同步',
          subtitle: current.hasError || secrets.hasError
              ? '配置读取失败，点击重试'
              : current.isLoading || secrets.isLoading
              ? '正在读取本机配置…'
              : last != null
              ? '上次同步 ${DateTime.fromMillisecondsSinceEpoch(last).toString().substring(0, 16)}\n${settings!.lastSyncMessage}'
              : settings?.serverUrl.isNotEmpty == true
              ? '已配置 · 尚未同步'
              : '配置服务器与远端目录',
          trailing: Icon(
            FLucideIcons.refreshCw,
            size: 16,
            color: context.gemiColors.mutedText,
          ),
          enabled: current.hasError || secrets.hasError || ready,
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
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final sync in [false, true])
                  GemiActionButton(
                    icon: sync ? FLucideIcons.refreshCw : FLucideIcons.wifi,
                    label: sync ? '立即同步' : '测试连接',
                    onPressed: !ready
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => _DavOperation(sync),
                          ),
                  ),
              ],
            ),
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
            GemiSwitchTile(
              title: '保留本机画布基底',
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
