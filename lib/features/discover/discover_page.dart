import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../shared/widgets/catalog.dart';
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
    final history = ref.watch(watchHistoryProvider);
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
        if (!empty) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1260),
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      kGemiNekoHeaderHeight + 12,
                      16,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (history.isNotEmpty) ...[
                            Text('继续观看', style: text.titleLarge),
                            SizedBox(
                              height: 96,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: history.length,
                                itemBuilder: (_, i) => SizedBox(
                                  width: 258,
                                  child: ResumeTile(history[i]),
                                ),
                              ),
                            ),
                          ],
                          actions,
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ),
                  if (current != null)
                    ..._buildLatestSlivers(context, ref, channel, bottom)
                  else
                    SliverToBoxAdapter(child: SizedBox(height: bottom)),
                ],
              ),
            ),
          );
        }
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(0, kGemiNekoHeaderHeight, 0, bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (box.maxHeight - kGemiNekoHeaderHeight - bottom)
                  .clamp(0, double.infinity),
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

typedef _Feed = ({List<VodSummary> items, List<String> errors, int pending});

final _latestProvider = StreamProvider.autoDispose<_Feed>((ref) async* {
  // 测活只改变延迟和状态，无需重新请求海报。
  ref.watch(
    importedSourcesProvider.select(
      (sources) =>
          Object.hashAll(sources.where((s) => s.enabled).map((s) => s.site)),
    ),
  );
  final sites = ref
      .read(importedSourcesProvider)
      .where((s) => s.enabled)
      .map((s) => s.site)
      .toList();
  final client = ref.watch(macCmsClientProvider);
  final token = CancelToken();
  ref.onDispose(() => token.cancel());
  final items = <VodSummary>[];
  final errors = <String>[];
  int pending = sites.length;
  await for (final result in concurrentSources(sites, (site, t) async {
    try {
      final page = await client.fetchLatest(site, cancelToken: t);
      return (page.items, '');
    } catch (e) {
      return (
        <VodSummary>[],
        '${site.name} · ${MacCmsClient.safeErrorSummary(e)}',
      );
    }
  }, cancelToken: token)) {
    items.addAll(result.$1);
    if (result.$2.isNotEmpty) errors.add(result.$2);
    yield (
      items: List<VodSummary>.of(items),
      errors: List<String>.of(errors),
      pending: --pending,
    );
  }
});

final RegExp _animeRe = RegExp('番剧|动漫|动画|卡通');
final RegExp _excludedRe = RegExp(
  '综艺|动漫|动画|番剧|漫剧|短剧|爽剧|短片|预告|解说|伦理|理论|写真|擦边|福利|里番|少儿|体育|赛事|演唱会|AI',
  caseSensitive: false,
);
final RegExp _cinemaRe = RegExp(r'电影|电视剧|连续剧|剧集|片$|剧$');

List<Widget> _buildLatestSlivers(
  BuildContext context,
  WidgetRef ref,
  GemiNekoChannel channel,
  double bottom,
) {
  final aggregator = ref.watch(cinemaAggregatorProvider);
  final AsyncValue<_Feed> asyncFeed = ref.watch(_latestProvider);
  return asyncFeed.when(
    skipLoadingOnRefresh: false,
    loading: () => <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        sliver: const SliverToBoxAdapter(child: LinearProgressIndicator()),
      ),
    ],
    error: (e, _) => <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        sliver: SliverToBoxAdapter(
          child: Recovery(
            MacCmsClient.safeErrorSummary(e),
            retry: () => ref.invalidate(_latestProvider),
          ),
        ),
      ),
    ],
    data: (feed) {
      final all = feed.items.where((v) {
        return channel == GemiNekoChannel.anime
            ? _animeRe.hasMatch(v.typeName)
            : !_excludedRe.hasMatch(v.typeName) && _cinemaRe.hasMatch(v.typeName);
      }).toList();
      final items = aggregator.deduplicateLatest(all);
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('最近更新', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (feed.pending > 0) const LinearProgressIndicator(),
                if (feed.errors.isNotEmpty)
                  Recovery(
                    feed.errors.join('\n'),
                    retry: () => ref.invalidate(_latestProvider),
                    switchSource: () => context.go('/browse'),
                  ),
                if (items.isEmpty && feed.pending == 0 && feed.errors.isEmpty)
                  const Text('当前频道暂无更新，可前往片库浏览全部分类。'),
              ],
            ),
          ),
        ),
        if (items.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
            sliver: SliverPosterGrid(items, allItems: all),
          )
        else
          SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ];
    },
  );
}
