import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/moon_scene.dart';
import '../../shared/widgets/source_import_sheet.dart';

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});
  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final List<ManagedSource> enabled = sites.where((s) => s.enabled).toList();
    final ManagedSource? current =
        enabled.where((s) => s.site.sourceKey == selected).firstOrNull ??
        enabled.firstOrNull;
    final GemiNekoChannel channel = ref.watch(activeChannelProvider);
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool empty = sites.isEmpty;
    final TextTheme text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, box) {
        final Widget scene = SizedBox(
          height: (box.maxHeight * (wide ? 0.57 : 0.39)).clamp(172, 360),
          width: double.infinity,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (Rect bounds) =>
                (wide
                        ? const RadialGradient(
                            radius: 0.5,
                            colors: [Colors.white, Colors.transparent],
                            stops: [0.76, 1],
                          )
                        : const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0, 0.16, 0.79, 1],
                          ))
                    .createShader(bounds),
            child: MoonScene(anime: channel == GemiNekoChannel.anime),
          ),
        );
        final Widget actions = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                empty ? '从这里开始观影' : '${channel.label}频道',
                textAlign: TextAlign.center,
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              if (empty) ...[
                const Text('零内置源 · 纯本地客户端'),
                const SizedBox(height: 24),
                SquishPlayButton(
                  '导入外部片源',
                  icon: Icons.add_rounded,
                  onPressed: () => showSourceImportSheet(context),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final String format in [
                      'MoonTV',
                      'TVBox',
                      'LibreTV',
                      'Base58',
                    ])
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: context.gemiColors.subtleSurface,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(format, style: text.labelMedium),
                      ),
                  ],
                ),
              ] else ...[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: Text(
                      current?.site.name ?? '所有片源已停用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '外部片源 · 已启用 ${enabled.length} / ${sites.length}',
                    ),
                    trailing: enabled.length > 1
                        ? IconButton(
                            tooltip: '切换片源',
                            icon: const Icon(Icons.swap_horiz_rounded),
                            onPressed: () => setState(() {
                              selected =
                                  enabled[(enabled.indexOf(current!) + 1) %
                                          enabled.length]
                                      .site
                                      .sourceKey;
                            }),
                          )
                        : null,
                    onTap: () => context.go('/settings'),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: () =>
                          context.go('/browse', extra: current?.site.sourceKey),
                      child: const Text('进入片库'),
                    ),
                    TextButton(
                      onPressed: () => context.go('/settings'),
                      child: const Text('管理片源'),
                    ),
                    IconButton(
                      tooltip: '导入订阅',
                      onPressed: () => showSourceImportSheet(context),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: () => context.push('/player'),
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: const Text('体验播放器交互'),
              ),
            ],
          ),
        );
        final double bottom = wide ? 32 : 110;
        return SingleChildScrollView(
          padding: EdgeInsets.only(bottom: bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (box.maxHeight - bottom).clamp(0, double.infinity),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: scene),
                          Expanded(child: actions),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [scene, actions],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}
