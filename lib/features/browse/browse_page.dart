import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});
  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  int category = 0;
  String? selected;
  String? _lastAppliedExtra;
  static const labels = ['全部', '电影', '剧集', '番剧'];

  // 分页状态直接收口到单一 CustomScrollView 以便 SliverPosterGrid 真正懒加载虚拟化。
  ParsedSourceSite? _loadedSite;
  int? _loadedType;
  int _loadedCategory = -1;
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  String? _error;
  CancelToken? _token;
  final List<VodSummary> _items = <VodSummary>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? extra = GoRouterState.of(context).extra;
    if (extra is String && extra != _lastAppliedExtra) {
      _lastAppliedExtra = extra;
      selected = extra;
    } else if (extra == null) {
      _lastAppliedExtra = null;
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  void _syncPagination(ParsedSourceSite site, int? targetType, int cat) {
    if (_loadedSite == site &&
        _loadedCategory == cat &&
        _loadedType != null &&
        targetType != null) {
      return;
    }
    if (_loadedSite == site && _loadedCategory == cat) {
      return;
    }
    _resetAndFetch(site, targetType, cat);
  }

  void _resetAndFetch(ParsedSourceSite site, int? targetType, int cat) {
    _token?.cancel();
    _loadedSite = site;
    _loadedType = targetType;
    _loadedCategory = cat;
    _page = 0;
    _more = true;
    _items.clear();
    _error = null;
    _fetchNext();
  }

  void _changeType(ParsedSourceSite site, int? value) {
    if (value == _loadedType && _loadedSite == site) return;
    _token?.cancel();
    setState(() {
      _loadedSite = site;
      _loadedType = value;
      _page = 0;
      _more = true;
      _items.clear();
      _error = null;
    });
    _fetchNext();
  }

  Future<void> _fetchNext() async {
    final ParsedSourceSite? site = _loadedSite;
    if (site == null) return;
    final CancelToken request = CancelToken();
    _token = request;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final VodPageResult result = await ref
          .read(macCmsClientProvider)
          .fetchLatest(
            site,
            typeId: _loadedType,
            page: _page + 1,
            cancelToken: request,
          );
      if (request.isCancelled || !mounted) return;
      if (result.page <= _page) throw const FormatException('片源返回了重复页码');
      setState(() {
        _page = result.page;
        _more = _page < result.pageCount;
        _items.addAll(result.items);
      });
    } catch (e) {
      if (!request.isCancelled && mounted) {
        setState(() => _error = MacCmsClient.safeErrorSummary(e));
      }
    } finally {
      if (mounted && !request.isCancelled) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> sites = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => !s.site.isManga)
        .toList();
    final List<ManagedSource> enabled = sites.where((s) => s.enabled).toList();
    final String? current = enabled.any((s) => s.site.sourceKey == selected)
        ? selected
        : enabled.firstOrNull?.site.sourceKey;
    final ParsedSourceSite? currentSite = current == null
        ? null
        : enabled.firstWhere((s) => s.site.sourceKey == current).site;

    if ((currentSite == null || currentSite.isKazumi) && _loadedSite != null) {
      _token?.cancel();
      _loadedSite = null;
      _loadedCategory = -1;
      _items.clear();
    }

    void switchSource() {
      if (enabled.length < 2) {
        context.go('/settings');
      } else {
        setState(
          () => selected = enabled
              .firstWhere((s) => s.site.sourceKey != current)
              .site
              .sourceKey,
        );
      }
    }

    final List<Widget> catalogSlivers = currentSite == null
        ? const <Widget>[]
        : currentSite.isManga
        ? const [
            SliverPadding(
              padding: EdgeInsets.all(20),
              sliver: SliverToBoxAdapter(
                child: Text('该源为声明式漫画源，请切换至发现页「漫画」频道搜索与阅读'),
              ),
            ),
          ]
        : currentSite.isKazumi
        ? const [
            SliverPadding(
              padding: EdgeInsets.all(20),
              sliver: SliverToBoxAdapter(
                child: Text('该源为 Kazumi 规则源，请使用右上角搜索查找番剧'),
              ),
            ),
          ]
        : _buildCatalogSlivers(currentSite, switchSource);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                20,
                kGemiNekoHeaderHeight + 12,
                20,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SpringSegments(
                      labels: labels,
                      index: category,
                      onChanged: (i) => setState(() => category = i),
                    ),
                    const SizedBox(height: 32),
                    Text('可用片源', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 14),
                    if (enabled.isEmpty) ...[
                      Text(sites.isEmpty ? '尚未导入外部片源' : '所有片源均已停用，请在设置中启用。'),
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SquishPlayButton(
                          sites.isEmpty ? '导入外部片源' : '管理片源',
                          icon: sites.isEmpty ? Icons.add : Icons.tune,
                          onPressed: () => sites.isEmpty
                              ? showSourceImportSheet(context)
                              : context.go('/settings'),
                        ),
                      ),
                    ] else ...[
                      if (enabled.length <= 6)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final ManagedSource s in enabled)
                              FilterChip(
                                label: Text(
                                  s.site.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                selected: s.site.sourceKey == current,
                                onSelected: (bool active) => setState(
                                  () => selected = active
                                      ? s.site.sourceKey
                                      : null,
                                ),
                              ),
                          ],
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final ManagedSource s in enabled)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: FilterChip(
                                    label: Text(
                                      s.site.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    selected: s.site.sourceKey == current,
                                    onSelected: (bool active) => setState(
                                      () => selected = active
                                          ? s.site.sourceKey
                                          : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      Text(
                        '${labels[category]} · ${currentSite?.name ?? '未选片源'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            ...catalogSlivers,
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.sizeOf(context).width >= 840 ? 32 : 120,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCatalogSlivers(
    ParsedSourceSite site,
    VoidCallback switchSource,
  ) {
    return ref
        .watch(_categories(site))
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const <Widget>[
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              sliver: SliverPosterGridSkeleton(itemCount: 8),
            ),
          ],
          error: (e, _) => <Widget>[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: Recovery(
                  MacCmsClient.safeErrorSummary(e),
                  retry: () => ref.invalidate(_categories(site)),
                  switchSource: switchSource,
                ),
              ),
            ),
          ],
          data: (categories) {
            final RegExp pattern = RegExp(
              ['', r'电影|影片|片$', r'剧集|电视剧|连续剧|剧$', '番剧|动漫|动画'][category],
            );
            final List<MacCmsCategory> matches = categories
                .where(
                  (c) =>
                      pattern.hasMatch(c.name) &&
                      !(category == 2 && c.name.contains('番剧')),
                )
                .toList();
            final int? initialType = category == 0
                ? null
                : matches.firstOrNull?.typeId;
            if (_loadedSite != site || _loadedCategory != category) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _syncPagination(site, initialType, category);
              });
            }
            return <Widget>[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (category != 0 && matches.isEmpty)
                        const Text('片源未提供相应分类，当前显示全部作品。'),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: const Text('全部分类'),
                                selected: _loadedType == null,
                                onSelected: (_) => _changeType(site, null),
                              ),
                            ),
                            for (final c in categories)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(c.name),
                                  selected: _loadedType == c.typeId,
                                  onSelected: (_) =>
                                      _changeType(site, c.typeId),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_items.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverPosterGrid(_items, heroScope: 'browse'),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: _loading
                      ? const LinearProgressIndicator()
                      : _error != null
                      ? Recovery(
                          _error!,
                          retry: _fetchNext,
                          switchSource: switchSource,
                        )
                      : _more
                      ? OutlinedButton(
                          onPressed: _fetchNext,
                          child: const Text('加载更多'),
                        )
                      : _items.isEmpty
                      ? const Text('当前分类暂无作品')
                      : const SizedBox.shrink(),
                ),
              ),
            ];
          },
        );
  }
}

final _categories = FutureProvider.autoDispose
    .family<List<MacCmsCategory>, ParsedSourceSite>((ref, site) {
      final token = CancelToken();
      ref.onDispose(() => token.cancel());
      return ref
          .watch(macCmsClientProvider)
          .fetchCategories(site, cancelToken: token);
    }, retry: (_, _) => null);
