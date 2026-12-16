import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../data/backup/local_backup.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/morphing_top_search.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';
import '../manga/manga_reader_page.dart';

enum _BrowseDomain { video, manga }

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});
  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  _BrowseDomain? _manualDomain;
  String? _selectedVideo;
  String? _selectedManga;
  Object? _lastAppliedExtra;
  String? _pendingExtraSourceKey;
  ({String sourceKey, String title, String message, bool disabled})?
  _unavailableTarget;

  void _consumeTargetSource(String sourceKey, List<ManagedSource> allSources) {
    _pendingExtraSourceKey = null;
    final ManagedSource? matched = allSources
        .where((ManagedSource s) => s.site.sourceKey == sourceKey)
        .firstOrNull;
    if (matched == null) {
      _unavailableTarget = (
        sourceKey: sourceKey,
        title: '未找到目标源',
        message: '标识为「$sourceKey」的源不存在或已被删除，未自动切换至其他源。',
        disabled: false,
      );
      return;
    }
    final _BrowseDomain targetDomain = matched.site.isManga
        ? _BrowseDomain.manga
        : _BrowseDomain.video;
    _manualDomain = targetDomain;
    if (!matched.enabled) {
      _unavailableTarget = (
        sourceKey: sourceKey,
        title: '${matched.site.name} 已停用',
        message: '该源当前已停用，未自动切换至其他源。可在设置中启用，或手动查看其他可用源。',
        disabled: true,
      );
      return;
    }
    _unavailableTarget = null;
    if (matched.site.isManga) {
      _selectedManga = sourceKey;
    } else {
      _selectedVideo = sourceKey;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? extra = GoRouterState.of(context).extra;
    if (extra == null) {
      _lastAppliedExtra = null;
      _pendingExtraSourceKey = null;
      return;
    }
    if (extra == _lastAppliedExtra) return;
    final String? sourceKey = switch (extra) {
      String key => key,
      (:String sourceKey, nonce: int _) => sourceKey,
      _ => null,
    };
    if (sourceKey == null) return;
    _lastAppliedExtra = extra;
    final AsyncValue<LocalBackup> snapshot = ref.read(localDataProvider);
    if (snapshot.isLoading) {
      _pendingExtraSourceKey = sourceKey;
      _unavailableTarget = null;
    } else {
      _consumeTargetSource(sourceKey, ref.read(importedSourcesProvider));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<LocalBackup>>(localDataProvider, (_, next) {
      if (!next.isLoading && _pendingExtraSourceKey != null) {
        final String key = _pendingExtraSourceKey!;
        setState(
          () => _consumeTargetSource(key, ref.read(importedSourcesProvider)),
        );
      }
    });

    final List<ManagedSource> allSources = ref.watch(importedSourcesProvider);

    // 若目标停用源在设置页被重新启用，自动恢复并选中该源。
    final unavailable = _unavailableTarget;
    if (unavailable != null && unavailable.disabled) {
      final ManagedSource? reEnabled = allSources
          .where(
            (ManagedSource s) =>
                s.site.sourceKey == unavailable.sourceKey && s.enabled,
          )
          .firstOrNull;
      if (reEnabled != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_unavailableTarget?.sourceKey == unavailable.sourceKey) {
            setState(
              () => _consumeTargetSource(unavailable.sourceKey, allSources),
            );
          }
        });
      }
    }

    final List<ManagedSource> videoSites = allSources
        .where((ManagedSource s) => !s.site.isManga)
        .toList();
    final List<ManagedSource> mangaSites = allSources
        .where((ManagedSource s) => s.site.isManga)
        .toList();
    final List<ManagedSource> enabledVideo = videoSites
        .where((ManagedSource s) => s.enabled)
        .toList();
    final List<ManagedSource> enabledManga = mangaSites
        .where((ManagedSource s) => s.enabled)
        .toList();

    // 自动选域对称策略：优先唯一存在可用源的域，避免漫画全停用却有可用影视源时落入停用空态。
    final _BrowseDomain domain =
        _manualDomain ??
        (enabledVideo.isEmpty && enabledManga.isNotEmpty
            ? _BrowseDomain.manga
            : enabledManga.isEmpty && enabledVideo.isNotEmpty
            ? _BrowseDomain.video
            : videoSites.isEmpty && mangaSites.isNotEmpty
            ? _BrowseDomain.manga
            : ref.watch(activeChannelProvider) == GemiNekoChannel.manga &&
                  mangaSites.isNotEmpty
            ? _BrowseDomain.manga
            : _BrowseDomain.video);

    final bool isManga = domain == _BrowseDomain.manga;
    final List<ManagedSource> sites = isManga ? mangaSites : videoSites;
    final List<ManagedSource> enabled = isManga ? enabledManga : enabledVideo;
    final String? selectedKey = isManga ? _selectedManga : _selectedVideo;
    final ManagedSource? current =
        enabled
            .where((ManagedSource s) => s.site.sourceKey == selectedKey)
            .firstOrNull ??
        enabled.firstOrNull;
    final bool shortcuts = enabled.length > 1 && enabled.length <= 6;

    void switchDomain(_BrowseDomain next) {
      if (domain == next &&
          _manualDomain == next &&
          _unavailableTarget == null) {
        return;
      }
      setState(() {
        _pendingExtraSourceKey = null;
        _unavailableTarget = null;
        _manualDomain = next;
      });
    }

    void select(String key) => setState(() {
      _pendingExtraSourceKey = null;
      _unavailableTarget = null;
      _manualDomain = domain;
      if (isManga) {
        _selectedManga = key;
      } else {
        _selectedVideo = key;
      }
    });

    Future<void> pick() async {
      if (current == null) return;
      final String? key = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (_) => _BrowseSourcePickerSheet(
          enabled,
          current.site.sourceKey,
          hintText: isManga ? '搜索漫画源' : '搜索片源',
          emptyText: isManga ? '未找到匹配漫画源' : '未找到匹配片源',
        ),
      );
      if (mounted && key != null) select(key);
    }

    Widget buildSourceRow(ManagedSource activeSource) => LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final GemiNekoSemanticColors gemi = context.gemiColors;
        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth * (shortcuts ? .64 : 1),
              ),
              child: Semantics(
                button: true,
                label: isManga
                    ? '切换漫画源，当前 ${activeSource.site.name}'
                    : '切换片源，当前 ${activeSource.site.name}',
                child: Material(
                  color: gemi.elevatedSurface,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: gemi.glassBorder, width: 0.7),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const Key('browse-source-trigger'),
                    onTap: pick,
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 36),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _HealthDot(activeSource),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  activeSource.site.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              if (activeSource.lastLatencyMs != null)
                                _Latency(activeSource.lastLatencyMs!),
                              const SizedBox(width: 4),
                              Icon(
                                FLucideIcons.chevronsUpDown,
                                size: 13.5,
                                color: gemi.mutedText,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (shortcuts)
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final ManagedSource source in enabled)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: GemiFilterPill(
                            label: source.site.name,
                            selected: source == activeSource,
                            onTap: () => select(source.site.sourceKey),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );

    final Widget domainBar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              GemiFilterPill(
                key: const Key('browse-domain-video'),
                label: '影视番剧',
                selected: !isManga,
                leading: const Padding(
                  padding: EdgeInsets.only(right: 5),
                  child: Icon(FLucideIcons.clapperboard),
                ),
                trailing: enabledVideo.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: 5),
                        child: Text('${enabledVideo.length}'),
                      ),
                onTap: () => switchDomain(_BrowseDomain.video),
              ),
              const SizedBox(width: 8),
              GemiFilterPill(
                key: const Key('browse-domain-manga'),
                label: '漫画',
                selected: isManga,
                leading: const Padding(
                  padding: EdgeInsets.only(right: 5),
                  child: Icon(FLucideIcons.bookOpen),
                ),
                trailing: enabledManga.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: 5),
                        child: Text('${enabledManga.length}'),
                      ),
                onTap: () => switchDomain(_BrowseDomain.manga),
              ),
            ],
          ),
        ),
      ),
    );

    Widget buildUnavailableNotice(
      ({String sourceKey, String title, String message, bool disabled}) notice,
    ) => ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        GemiSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          children: [
            Text(notice.title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(notice.message, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => context.go('/settings'),
                  icon: const Icon(FLucideIcons.slidersHorizontal, size: 15),
                  label: const Text('管理片源'),
                ),
                if (enabled.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _unavailableTarget = null),
                    icon: const Icon(FLucideIcons.layoutGrid, size: 15),
                    label: Text(isManga ? '浏览可用漫画源' : '浏览可用片源'),
                  ),
              ],
            ),
          ],
        ),
      ],
    );

    Widget buildEmpty() {
      final bool empty = sites.isEmpty;
      final String message = isManga
          ? (empty ? '尚未导入漫画规则源' : '所有漫画源均已停用，请在设置中启用。')
          : (empty ? '尚未导入外部片源' : '所有片源均已停用，请在设置中启用。');
      final String primaryLabel = empty
          ? (isManga ? '导入漫画规则源' : '导入外部片源')
          : '管理片源';
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SquishPlayButton(
                primaryLabel,
                icon: empty
                    ? FLucideIcons.plus
                    : FLucideIcons.slidersHorizontal,
                onPressed: () => empty
                    ? showSourceImportSheet(context)
                    : context.go('/settings'),
              ),
              if (isManga && empty)
                OutlinedButton.icon(
                  onPressed: () => context.push(
                    '/manga/read',
                    extra: const MangaReaderLaunchArgs.demo(),
                  ),
                  icon: const Icon(FLucideIcons.bookOpen, size: 16),
                  label: const Text('体验漫画阅读器'),
                ),
              if (!isManga && enabledManga.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => switchDomain(_BrowseDomain.manga),
                  icon: const Icon(FLucideIcons.bookOpen, size: 16),
                  label: const Text('浏览漫画索引'),
                ),
              if (isManga && enabledVideo.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => switchDomain(_BrowseDomain.video),
                  icon: const Icon(FLucideIcons.clapperboard, size: 16),
                  label: const Text('浏览影视番剧'),
                ),
            ],
          ),
        ],
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          padding: const EdgeInsets.only(top: kGemiNekoHeaderHeight),
          child: Column(
            children: [
              domainBar,
              Expanded(
                child: unavailable != null
                    ? buildUnavailableNotice(unavailable)
                    : _pendingExtraSourceKey != null
                    ? const Center(child: CatalogLoading('正在载入目标源'))
                    : current == null
                    ? buildEmpty()
                    : isManga
                    ? _MangaSiteCatalog(
                        key: ValueKey<ParsedSourceSite>(current.site),
                        site: current.site,
                        sourceRow: buildSourceRow(current),
                        hasMultipleSources: enabled.length > 1,
                        switchSource: enabled.length > 1
                            ? pick
                            : () => context.go('/settings'),
                      )
                    : _SiteCatalog(
                        key: ValueKey<ParsedSourceSite>(current.site),
                        site: current.site,
                        sourceRow: buildSourceRow(current),
                        switchSource: enabled.length > 1
                            ? pick
                            : () => context.go('/settings'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HealthDot extends StatelessWidget {
  const _HealthDot(this.source);
  final ManagedSource source;
  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final (color, label) = switch (source.lastStatus) {
      'OK' => (gemi.adShieldSuccess, '可用'),
      'FAILED' => (Theme.of(context).colorScheme.error, '测活失败'),
      _ => (gemi.mutedText, '未测活'),
    };
    return Semantics(
      label: label,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

class _Latency extends StatelessWidget {
  const _Latency(this.ms);
  final int ms;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: context.gemiColors.subtleSurface,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      '${ms}ms',
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
        color: context.gemiColors.mutedText,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _BrowseSourcePickerSheet extends StatefulWidget {
  const _BrowseSourcePickerSheet(
    this.sources,
    this.current, {
    required this.hintText,
    required this.emptyText,
  });
  final List<ManagedSource> sources;
  final String current;
  final String hintText;
  final String emptyText;
  @override
  State<_BrowseSourcePickerSheet> createState() =>
      _BrowseSourcePickerSheetState();
}

class _BrowseSourcePickerSheetState extends State<_BrowseSourcePickerSheet> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches =
        widget.sources.indexed.where((entry) {
          final site = entry.$2.site;
          return site.name.toLowerCase().contains(query) ||
              site.sourceKey.toLowerCase().contains(query);
        }).toList()..sort((a, b) {
          final left = a.$2, right = b.$2;
          if ((left.lastStatus == 'FAILED') != (right.lastStatus == 'FAILED')) {
            return left.lastStatus == 'FAILED' ? 1 : -1;
          }
          final latency = (left.lastLatencyMs ?? 0x7fffffff).compareTo(
            right.lastLatencyMs ?? 0x7fffffff,
          );
          return latency == 0 ? a.$1.compareTo(b.$1) : latency;
        });
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .68,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                decoration: InputDecoration(
                  hintText: widget.hintText,
                  prefixIcon: const Icon(FLucideIcons.search, size: 16),
                ),
                onChanged: (value) =>
                    setState(() => query = value.trim().toLowerCase()),
              ),
              const SizedBox(height: 6),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: matches.isEmpty ? 1 : matches.length,
                  itemBuilder: (context, i) {
                    if (matches.isEmpty) {
                      return ListTile(title: Text(widget.emptyText));
                    }
                    final source = matches[i].$2;
                    final active = source.site.sourceKey == widget.current;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      selected: active,
                      selectedColor: context.gemiColors.readableAccent,
                      leading: _HealthDot(source),
                      title: Text(
                        source.site.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (source.lastLatencyMs != null)
                            _Latency(source.lastLatencyMs!),
                          if (active) ...[
                            const SizedBox(width: 6),
                            const Icon(FLucideIcons.check, size: 16),
                          ],
                        ],
                      ),
                      onTap: () =>
                          Navigator.pop(context, source.site.sourceKey),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// 站点变更时按站点标识重建，旧分类和在途请求随旧视图一起释放。
class _SiteCatalog extends ConsumerStatefulWidget {
  const _SiteCatalog({
    super.key,
    required this.site,
    required this.sourceRow,
    required this.switchSource,
  });
  final ParsedSourceSite site;
  final Widget sourceRow;
  final VoidCallback switchSource;
  @override
  ConsumerState<_SiteCatalog> createState() => _SiteCatalogState();
}

class _SiteCatalogState extends ConsumerState<_SiteCatalog> {
  final List<VodSummary> _items = [];
  final Set<String> _seenIds = <String>{};
  final _scroll = ScrollController(keepScrollOffset: false);
  List<MacCmsCategory>? _categories;
  CancelToken? _token;
  int? _type;
  int _page = 0;
  bool _loading = false, _more = true, _autoPaused = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.site.isKazumi) _fetchNext();
  }

  @override
  void dispose() {
    _token?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload({bool refresh = false, int? type}) {
    _token?.cancel();
    _loading = false;
    _page = 0;
    _more = true;
    _autoPaused = false;
    _items.clear();
    _seenIds.clear();
    if (refresh) {
      _categories = null;
    } else {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _type = type;
    }
    return _fetchNext();
  }

  Future<void> _fetchNext({bool manual = false}) async {
    if (_loading || !_more || widget.site.isKazumi) return;
    final int requestedPage = _page + 1;
    final request = CancelToken();
    _token = request;
    setState(() {
      _loading = true;
      _error = null;
      if (manual) _autoPaused = false;
    });
    try {
      final client = ref.read(macCmsClientProvider);
      if (_categories == null) {
        final categories = await client.fetchCategories(
          widget.site,
          cancelToken: request,
        );
        if (request.isCancelled || !mounted || !identical(_token, request)) {
          return;
        }
        setState(() {
          _categories = categories;
          if (!categories.any((c) => c.typeId == _type)) _type = null;
        });
      }
      final result = await client.fetchLatest(
        widget.site,
        typeId: _type,
        page: requestedPage,
        cancelToken: request,
      );
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      if (result.page != requestedPage) {
        throw const FormatException('片源返回了重复或异常页码');
      }
      _page = result.page;
      int added = 0;
      for (final VodSummary item in result.items) {
        if (_seenIds.add('${item.sourceKey}:${item.vodId}')) {
          _items.add(item);
          added++;
        }
      }
      _more = _page < result.pageCount;
      // 空页或整页全部重复时停止自动推进，避免持续触底空转请求；保留手动尝试入口。
      _autoPaused = _more && added == 0;
    } catch (e) {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        _error = MacCmsClient.safeErrorSummary(e);
      }
    } finally {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    final rowHeight =
        48.0 + (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 32);
    return RefreshIndicator(
      onRefresh: () => _reload(refresh: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          if (_error == null && !_autoPaused && approachingCatalogEnd(event)) {
            _fetchNext();
          }
          return false;
        },
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _FilterHeader(
                rowHeight * (categories == null ? 1 : 2) + 8,
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(height: rowHeight, child: widget.sourceRow),
                    if (categories != null)
                      SizedBox(
                        height: rowHeight,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final c in <MacCmsCategory?>[
                                null,
                                ...categories,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: GemiFilterPill(
                                    label: c?.name ?? '全部分类',
                                    selected: _type == c?.typeId,
                                    onTap: () {
                                      if (_type != c?.typeId) {
                                        _reload(type: c?.typeId);
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: TweenAnimationBuilder<double>(
                  key: ValueKey(_type),
                  tween: Tween(begin: 0, end: 1),
                  duration: GemiNekoMotion.resolve(
                    context,
                    GemiNekoMotion.fast,
                  ),
                  curve: GemiNekoMotion.smoothOut,
                  builder: (_, opacity, child) =>
                      SliverOpacity(opacity: opacity, sliver: child),
                  child: SliverPosterGrid(_items, heroScope: 'browse'),
                ),
              )
            else if (_loading)
              const SliverPadding(
                padding: EdgeInsets.all(16),
                sliver: SliverPosterGridSkeleton(itemCount: 8),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.sizeOf(context).width >= 840 ? 32 : 120,
              ),
              sliver: SliverToBoxAdapter(
                child: widget.site.isKazumi
                    ? GemiSectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        children: [
                          Text(
                            MediaQuery.sizeOf(context).width >= 840
                                ? '该源为 Kazumi 规则源，请使用左侧搜索或 ⌘K 查找番剧'
                                : '该源为 Kazumi 规则源，请使用右上角搜索查找番剧',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.tonalIcon(
                              onPressed: () => GemiNekoShell.searchOf(
                                context,
                              ).open(domain: SearchDomain.video),
                              icon: const Icon(FLucideIcons.search, size: 15),
                              label: const Text('去搜索番剧'),
                            ),
                          ),
                        ],
                      )
                    : _error != null
                    ? Recovery(
                        _error!,
                        retry: () => _fetchNext(manual: true),
                        switchSource: widget.switchSource,
                      )
                    : _loading
                    ? const CatalogLoading('正在加载索引')
                    : _more
                    ? Center(
                        child: TextButton.icon(
                          onPressed: () => _fetchNext(manual: true),
                          icon: const Icon(FLucideIcons.chevronDown, size: 15),
                          label: Text(_autoPaused ? '尝试加载下一页' : '继续浏览'),
                        ),
                      )
                    : _items.isEmpty
                    ? const Text('当前分类暂无作品')
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单漫画源索引视图：
/// - 配置 `rankURL` 时按当前源直拉排行榜并支持下拉刷新、代理变更热重载与吸顶下刷新报错；
/// - 仅支持搜索的漫画规则提供直达漫画搜索与切源操作。
class _MangaSiteCatalog extends ConsumerStatefulWidget {
  const _MangaSiteCatalog({
    super.key,
    required this.site,
    required this.sourceRow,
    required this.hasMultipleSources,
    required this.switchSource,
  });

  final ParsedSourceSite site;
  final Widget sourceRow;
  final bool hasMultipleSources;
  final VoidCallback switchSource;

  @override
  ConsumerState<_MangaSiteCatalog> createState() => _MangaSiteCatalogState();
}

class _MangaSiteCatalogState extends ConsumerState<_MangaSiteCatalog> {
  final List<MangaSummary> _items = <MangaSummary>[];
  CancelToken? _token;
  bool _loading = false;
  String? _error;

  bool get _hasRank => widget.site.mangaRule.rankURL.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasRank) _load();
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_hasRank) return;
    _token?.cancel();
    final CancelToken request = CancelToken();
    _token = request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bool useProxy = widget.site.mangaRule.useProxy;
      final Dio dio = useProxy
          ? ref.read(metadataDioProvider)
          : ref.read(macCmsClientProvider).transport;
      final List<MangaSummary> fetched = await MangaClient(
        dio: dio,
        sourceKey: widget.site.sourceKey,
      ).fetchRank(widget.site.mangaRule, cancelToken: request);
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      final Set<String> seen = <String>{};
      final List<MangaSummary> deduped = <MangaSummary>[
        for (final MangaSummary item in fetched)
          if (seen.add(item.itemKey)) item,
      ];
      setState(() {
        _items
          ..clear()
          ..addAll(deduped);
      });
    } catch (e) {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        _error = MacCmsClient.safeErrorSummary(e);
      }
    } finally {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 仅对启用代理分流的排行榜漫画源监听代理配置变化，变更时取消旧请求并按新代理重试。
    if (widget.site.mangaRule.useProxy && _hasRank) {
      ref.listen<({bool enabled, String url})>(
        playerPrefsProvider.select(
          (PlayerAndNetworkPrefs p) => (
            enabled: p.proxySplitEnabled,
            url: p.metadataProxyUrl.trim(),
          ),
        ),
        (prev, next) {
          if (prev != next) {
            _load();
          }
        },
      );
    }

    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final double rowHeight =
        48.0 + (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 32);
    final Dio directDio = ref.watch(macCmsClientProvider).transport;
    final Dio proxyDio = ref.watch(metadataDioProvider);
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);

    final Widget scrollView = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _FilterHeader(
            rowHeight + 8,
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(height: rowHeight, child: widget.sourceRow),
            ),
          ),
        ),
        if (!_hasRank)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, wide ? 32 : 120),
            sliver: SliverToBoxAdapter(
              child: GemiSectionCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                children: [
                  Text(
                    '${widget.site.name} 仅支持按关键词搜索',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    wide
                        ? '该漫画规则未配置排行榜地址，可使用左侧搜索或 ⌘K 查找漫画，或切换至支持榜单的漫画源。'
                        : '该漫画规则未配置排行榜地址，可直接点击下方按钮搜索漫画，或切换至支持榜单的漫画源。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => GemiNekoShell.searchOf(
                          context,
                        ).open(domain: SearchDomain.manga),
                        icon: const Icon(FLucideIcons.search, size: 15),
                        label: const Text('搜索漫画'),
                      ),
                      if (widget.hasMultipleSources)
                        OutlinedButton.icon(
                          onPressed: widget.switchSource,
                          icon: const Icon(
                            FLucideIcons.chevronsUpDown,
                            size: 15,
                          ),
                          label: const Text('切换漫画源'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          )
        else ...[
          // 已有长榜单刷新失败时，将错误恢复条置顶展示在吸顶栏下方，同时保留旧内容。
          if (_items.isNotEmpty && _error != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Recovery(
                  '漫画列表刷新失败：$_error',
                  retry: _load,
                  switchSource: widget.switchSource,
                  switchLabel: '切换漫画源',
                ),
              ),
            ),
          if (_items.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              sliver: AdaptivePosterGrid(
                itemCount: _items.length,
                itemBuilder: (BuildContext context, int i) {
                  final MangaSummary item = _items[i];
                  final Dio coverDio = item.useProxy ? proxyDio : directDio;
                  final String coverKey =
                      item.useProxy && prefs.proxySplitEnabled
                      ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
                      : 'manga-cover';
                  final String heroTag =
                      'browse-manga:${item.sourceKey}:${item.mangaId}:$i';
                  return MediaPosterCard(
                    title: item.title,
                    subtitle: item.author,
                    coverUrl: item.coverUrl,
                    dio: coverDio,
                    proxyKey: coverKey,
                    headers: item.headers,
                    placeholderIcon: FLucideIcons.bookOpen,
                    heroTag: heroTag,
                    onTap: () => context.push(
                      Uri(
                        pathSegments: [
                          '',
                          'manga',
                          'detail',
                          item.sourceKey,
                          item.mangaId,
                        ],
                        queryParameters: {'hero': heroTag},
                      ).toString(),
                    ),
                  );
                },
              ),
            )
          else if (_loading)
            const SliverPadding(
              padding: EdgeInsets.all(16),
              sliver: SliverPosterGridSkeleton(itemCount: 8),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, wide ? 32 : 120),
            sliver: SliverToBoxAdapter(
              child: _items.isEmpty && _error != null
                  ? Recovery(
                      '漫画列表加载失败：$_error',
                      retry: _load,
                      switchSource: widget.switchSource,
                      switchLabel: '切换漫画源',
                    )
                  : _loading
                  ? const CatalogLoading('正在加载漫画榜')
                  : _items.isEmpty
                  ? GemiSectionCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      children: [
                        Text(
                          '当前漫画源热门榜暂无内容，可下拉刷新或直接搜索作品。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton.tonalIcon(
                            onPressed: () => GemiNekoShell.searchOf(
                              context,
                            ).open(domain: SearchDomain.manga),
                            icon: const Icon(FLucideIcons.search, size: 15),
                            label: const Text('搜索漫画'),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ],
    );

    if (!_hasRank) return scrollView;
    return RefreshIndicator(onRefresh: _load, child: scrollView);
  }
}

class _FilterHeader extends SliverPersistentHeaderDelegate {
  _FilterHeader(this.height, this.child);
  final double height;
  final Widget child;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  bool shouldRebuild(_FilterHeader oldDelegate) =>
      height != oldDelegate.height || child != oldDelegate.child;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gemi.canvas,
        border: Border(
          bottom: BorderSide(
            color: overlapsContent ? gemi.glassBorder : Colors.transparent,
            width: 0.6,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: child,
      ),
    );
  }
}
