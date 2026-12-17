import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/media_domain.dart';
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

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});
  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  MediaDomain? _manualDomain;
  String? _selectedCinema;
  String? _selectedAnime;
  String? _selectedManga;
  Object? _lastAppliedExtra;
  ({String sourceKey, MediaDomain? domain})? _pendingExtra;
  ({
    String sourceKey,
    MediaDomain? requestedDomain,
    String title,
    String message,
    bool disabled,
  })?
  _unavailableTarget;

  void _consumeTargetSource(
    String sourceKey,
    List<ManagedSource> allSources, {
    MediaDomain? requestedDomain,
  }) {
    _pendingExtra = null;
    final ManagedSource? matched = allSources
        .where((ManagedSource s) => s.site.sourceKey == sourceKey)
        .firstOrNull;
    if (matched == null) {
      _unavailableTarget = (
        sourceKey: sourceKey,
        requestedDomain: requestedDomain,
        title: '未找到目标源',
        message: '标识为「$sourceKey」的源不存在或已被删除，未自动切换至其他源。',
        disabled: false,
      );
      return;
    }
    final MediaDomain targetDomain = matched.site.isManga
        ? MediaDomain.manga
        : matched.site.isKazumi
        ? MediaDomain.anime
        : requestedDomain == MediaDomain.anime
        ? MediaDomain.anime
        : MediaDomain.cinema;
    _manualDomain = targetDomain;
    if (!matched.enabled) {
      _unavailableTarget = (
        sourceKey: sourceKey,
        requestedDomain: targetDomain,
        title: '${matched.site.name} 已停用',
        message: '该源当前已停用，未自动切换至其他源。可在设置中启用，或手动查看其他可用源。',
        disabled: true,
      );
      return;
    }
    _unavailableTarget = null;
    switch (targetDomain) {
      case MediaDomain.manga:
        _selectedManga = sourceKey;
      case MediaDomain.anime:
        _selectedAnime = sourceKey;
      case MediaDomain.cinema:
        _selectedCinema = sourceKey;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? extra = GoRouterState.of(context).extra;
    if (extra == null) {
      _lastAppliedExtra = null;
      _pendingExtra = null;
      return;
    }
    if (extra == _lastAppliedExtra) return;
    final ({String sourceKey, MediaDomain? domain})? parsed = switch (extra) {
      String key => (sourceKey: key, domain: null),
      (:String sourceKey, nonce: int _) => (sourceKey: sourceKey, domain: null),
      (:String sourceKey, nonce: int _, :MediaDomain? domain) => (
        sourceKey: sourceKey,
        domain: domain,
      ),
      _ => null,
    };
    if (parsed == null) return;
    _lastAppliedExtra = extra;
    final AsyncValue<LocalBackup> snapshot = ref.read(localDataProvider);
    if (snapshot.isLoading) {
      _pendingExtra = parsed;
      _unavailableTarget = null;
    } else {
      _consumeTargetSource(
        parsed.sourceKey,
        ref.read(importedSourcesProvider),
        requestedDomain: parsed.domain,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<LocalBackup>>(localDataProvider, (_, next) {
      if (!next.isLoading && _pendingExtra != null) {
        final pending = _pendingExtra!;
        setState(
          () => _consumeTargetSource(
            pending.sourceKey,
            ref.read(importedSourcesProvider),
            requestedDomain: pending.domain,
          ),
        );
      }
    });

    final List<ManagedSource> allSources = ref.watch(importedSourcesProvider);

    // 若目标停用源被重新启用或缺失源被重新导入，自动恢复并选中该源。
    final unavailable = _unavailableTarget;
    if (unavailable != null) {
      final ManagedSource? recovered = allSources
          .where(
            (ManagedSource s) =>
                s.site.sourceKey == unavailable.sourceKey && s.enabled,
          )
          .firstOrNull;
      if (recovered != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_unavailableTarget?.sourceKey == unavailable.sourceKey) {
            setState(
              () => _consumeTargetSource(
                unavailable.sourceKey,
                allSources,
                requestedDomain: unavailable.requestedDomain ?? _manualDomain,
              ),
            );
          }
        });
      }
    }

    final List<ManagedSource> cinemaSites = allSources
        .where((ManagedSource s) => !s.site.isManga && !s.site.isKazumi)
        .toList();
    final List<ManagedSource> animeSites = allSources
        .where((ManagedSource s) => !s.site.isManga)
        .toList();
    final List<ManagedSource> mangaSites = allSources
        .where((ManagedSource s) => s.site.isManga)
        .toList();

    final List<ManagedSource> enabledCinema = cinemaSites
        .where((ManagedSource s) => s.enabled)
        .toList();
    final List<ManagedSource> enabledAnime = animeSites
        .where((ManagedSource s) => s.enabled)
        .toList();
    final List<ManagedSource> enabledManga = mangaSites
        .where((ManagedSource s) => s.enabled)
        .toList();

    List<ManagedSource> sitesFor(MediaDomain d) => switch (d) {
      MediaDomain.cinema => cinemaSites,
      MediaDomain.anime => animeSites,
      MediaDomain.manga => mangaSites,
    };

    List<ManagedSource> enabledFor(MediaDomain d) => switch (d) {
      MediaDomain.cinema => enabledCinema,
      MediaDomain.anime => enabledAnime,
      MediaDomain.manga => enabledManga,
    };

    // 自动选域策略：优先发现页当前频道（若存在可用源），否则按 影视 → 番剧 → 漫画 选第一个存在可用源的域，避免掉入停用空态。
    final MediaDomain channelDomain = mediaDomainFromChannel(
      ref.watch(activeChannelProvider),
    );
    MediaDomain autoDomain() {
      if (enabledFor(channelDomain).isNotEmpty) return channelDomain;
      for (final MediaDomain candidate in MediaDomain.values) {
        if (enabledFor(candidate).isNotEmpty) return candidate;
      }
      if (sitesFor(channelDomain).isNotEmpty) return channelDomain;
      for (final MediaDomain candidate in MediaDomain.values) {
        if (sitesFor(candidate).isNotEmpty) return candidate;
      }
      return MediaDomain.cinema;
    }

    final MediaDomain domain = _manualDomain ?? autoDomain();
    final List<ManagedSource> sites = sitesFor(domain);
    final List<ManagedSource> enabled = enabledFor(domain);
    final String? selectedKey = switch (domain) {
      MediaDomain.cinema => _selectedCinema,
      MediaDomain.anime => _selectedAnime,
      MediaDomain.manga => _selectedManga,
    };
    final ManagedSource? current =
        enabled
            .where((ManagedSource s) => s.site.sourceKey == selectedKey)
            .firstOrNull ??
        enabled.firstOrNull;
    final bool shortcuts = enabled.length > 1 && enabled.length <= 6;

    void switchDomain(MediaDomain next, {String? selectSourceKey}) {
      if (domain == next &&
          _manualDomain == next &&
          _unavailableTarget == null &&
          selectSourceKey == null) {
        return;
      }
      setState(() {
        _pendingExtra = null;
        _unavailableTarget = null;
        _manualDomain = next;
        if (selectSourceKey != null) {
          switch (next) {
            case MediaDomain.cinema:
              _selectedCinema = selectSourceKey;
            case MediaDomain.anime:
              _selectedAnime = selectSourceKey;
            case MediaDomain.manga:
              _selectedManga = selectSourceKey;
          }
        }
      });
    }

    void select(String key) => setState(() {
      _pendingExtra = null;
      _unavailableTarget = null;
      _manualDomain = domain;
      switch (domain) {
        case MediaDomain.cinema:
          _selectedCinema = key;
        case MediaDomain.anime:
          _selectedAnime = key;
        case MediaDomain.manga:
          _selectedManga = key;
      }
    });

    final String pickerHint = switch (domain) {
      MediaDomain.cinema => '搜索片源',
      MediaDomain.anime => '搜索番剧源',
      MediaDomain.manga => '搜索漫画源',
    };
    final String pickerEmpty = switch (domain) {
      MediaDomain.cinema => '未找到匹配片源',
      MediaDomain.anime => '未找到匹配番剧源',
      MediaDomain.manga => '未找到匹配漫画源',
    };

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
          hintText: pickerHint,
          emptyText: pickerEmpty,
        ),
      );
      if (mounted && key != null) select(key);
    }

    Widget buildSourceRow(ManagedSource activeSource) => LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final GemiNekoSemanticColors gemi = context.gemiColors;
        final String semanticPrefix = switch (domain) {
          MediaDomain.cinema => '切换片源',
          MediaDomain.anime => '切换番剧源',
          MediaDomain.manga => '切换漫画源',
        };
        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth * (shortcuts ? .64 : 1),
              ),
              child: Semantics(
                button: true,
                label: '$semanticPrefix，当前 ${activeSource.site.name}',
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
              for (final (
                MediaDomain d,
                Key key,
                IconData icon,
                int count,
              ) in <(MediaDomain, Key, IconData, int)>[
                (
                  MediaDomain.cinema,
                  const Key('browse-domain-cinema'),
                  FLucideIcons.clapperboard,
                  enabledCinema.length,
                ),
                (
                  MediaDomain.anime,
                  const Key('browse-domain-anime'),
                  FLucideIcons.tv,
                  enabledAnime.length,
                ),
                (
                  MediaDomain.manga,
                  const Key('browse-domain-manga'),
                  FLucideIcons.bookOpen,
                  enabledManga.length,
                ),
              ])
                Padding(
                  padding: EdgeInsets.only(
                    right: d == MediaDomain.manga ? 0 : 8,
                  ),
                  child: GemiFilterPill(
                    key: key,
                    label: d.label,
                    selected: domain == d,
                    leading: Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Icon(icon),
                    ),
                    trailing: count > 0
                        ? Padding(
                            padding: const EdgeInsets.only(left: 5),
                            child: Text('$count'),
                          )
                        : null,
                    onTap: () => switchDomain(d),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    Widget buildUnavailableNotice(
      ({
        String sourceKey,
        MediaDomain? requestedDomain,
        String title,
        String message,
        bool disabled,
      })
      notice,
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
                    label: Text(switch (domain) {
                      MediaDomain.manga => '浏览可用漫画源',
                      MediaDomain.anime => '浏览可用番剧源',
                      MediaDomain.cinema => '浏览可用片源',
                    }),
                  ),
              ],
            ),
          ],
        ),
      ],
    );

    Widget buildEmpty() {
      final bool empty = sites.isEmpty;
      final String message = switch (domain) {
        MediaDomain.manga =>
          empty ? '尚未导入漫画规则源' : '所有漫画源均已停用，请在设置中启用。',
        MediaDomain.anime =>
          empty ? '尚未导入番剧源或影视综合源' : '所有番剧源均已停用，请在设置中启用。',
        MediaDomain.cinema =>
          empty ? '尚未导入外部片源' : '所有片源均已停用，请在设置中启用。',
      };
      final String primaryLabel = empty
          ? switch (domain) {
              MediaDomain.manga => '导入漫画规则源',
              MediaDomain.anime => '导入番剧规则源',
              MediaDomain.cinema => '导入外部片源',
            }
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
              if (domain == MediaDomain.manga && empty)
                OutlinedButton.icon(
                  onPressed: () => context.push(
                    '/manga/read',
                    extra: const MangaReaderLaunchArgs.demo(),
                  ),
                  icon: const Icon(FLucideIcons.bookOpen, size: 16),
                  label: const Text('体验漫画阅读器'),
                ),
              if (domain != MediaDomain.cinema && enabledCinema.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => switchDomain(MediaDomain.cinema),
                  icon: const Icon(FLucideIcons.clapperboard, size: 16),
                  label: const Text('浏览影视索引'),
                ),
              if (domain != MediaDomain.anime && enabledAnime.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => switchDomain(MediaDomain.anime),
                  icon: const Icon(FLucideIcons.tv, size: 16),
                  label: const Text('浏览番剧索引'),
                ),
              if (domain != MediaDomain.manga && enabledManga.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => switchDomain(MediaDomain.manga),
                  icon: const Icon(FLucideIcons.bookOpen, size: 16),
                  label: const Text('浏览漫画索引'),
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
                    : _pendingExtra != null
                    ? const Center(child: CatalogLoading('正在载入目标源'))
                    : current == null
                    ? buildEmpty()
                    : domain == MediaDomain.manga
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
                        key: ValueKey<(ParsedSourceSite, MediaDomain)>((
                          current.site,
                          domain,
                        )),
                        site: current.site,
                        animeOnly: domain == MediaDomain.anime,
                        sourceRow: buildSourceRow(current),
                        hasMultipleSources: enabled.length > 1,
                        switchSource: enabled.length > 1
                            ? pick
                            : () => context.go('/settings'),
                        switchToOtherDomain: () => switchDomain(
                          domain == MediaDomain.anime
                              ? MediaDomain.cinema
                              : MediaDomain.anime,
                          selectSourceKey: current.site.sourceKey,
                        ),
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

// 站点或媒体域变更时按 (site, domain) 重建，旧分类和在途请求随旧视图一起释放。
class _SiteCatalog extends ConsumerStatefulWidget {
  const _SiteCatalog({
    super.key,
    required this.site,
    required this.animeOnly,
    required this.sourceRow,
    required this.hasMultipleSources,
    required this.switchSource,
    required this.switchToOtherDomain,
  });
  final ParsedSourceSite site;
  final bool animeOnly;
  final Widget sourceRow;
  final bool hasMultipleSources;
  final VoidCallback switchSource;
  final VoidCallback switchToOtherDomain;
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
  bool _domainMismatch = false;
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
    _domainMismatch = false;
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
        final List<MacCmsCategory> rawCategories = await client.fetchCategories(
          widget.site,
          cancelToken: request,
        );
        if (request.isCancelled || !mounted || !identical(_token, request)) {
          return;
        }
        final List<MacCmsCategory> scoped = widget.animeOnly
            ? rawCategories
                  .where((MacCmsCategory c) => isAnimeTypeName(c.name))
                  .toList()
            : rawCategories
                  .where((MacCmsCategory c) => !isAnimeTypeName(c.name))
                  .toList();
        // 源存在分类，但目标域过滤后为空（例如番剧域选中了纯影视站，或影视域选中了纯动漫站）：不混播异域内容。
        final bool mismatched =
            (widget.animeOnly && scoped.isEmpty) ||
            (!widget.animeOnly && rawCategories.isNotEmpty && scoped.isEmpty);
        setState(() {
          _categories = scoped;
          _domainMismatch = mismatched;
          if (mismatched) {
            _more = false;
          } else if (widget.animeOnly) {
            if (!scoped.any((MacCmsCategory c) => c.typeId == _type)) {
              _type = scoped.first.typeId;
            }
          } else {
            if (!scoped.any((MacCmsCategory c) => c.typeId == _type)) {
              _type = null;
            }
          }
        });
        if (mismatched) return;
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
        // 所有分类请求统一过滤明确异域条目（即使服务端忽略分类参数 t 也不混入异域作品）；
        // 若条目缺失 typeName，则允许沿用当前已选分类归属。
        final String trimmedType = item.typeName.trim();
        if (trimmedType.isNotEmpty) {
          final bool itemIsAnime = isAnimeTypeName(trimmedType);
          if (widget.animeOnly ? !itemIsAnime : itemIsAnime) {
            continue;
          }
        }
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
    final List<MacCmsCategory>? categories = _categories;
    final bool showCategories = categories != null && categories.isNotEmpty;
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
                rowHeight * (showCategories ? 2 : 1) + 8,
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(height: rowHeight, child: widget.sourceRow),
                    if (showCategories)
                      SizedBox(
                        height: rowHeight,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final MacCmsCategory? c
                                  in <MacCmsCategory?>[
                                    if (!widget.animeOnly) null,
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
                  child: SliverPosterGrid(
                    _items,
                    heroScope: 'browse',
                    domain: widget.animeOnly
                        ? MediaDomain.anime
                        : MediaDomain.cinema,
                  ),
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
                              ).open(domain: SearchDomain.anime),
                              icon: const Icon(FLucideIcons.search, size: 15),
                              label: const Text('去搜索番剧'),
                            ),
                          ),
                        ],
                      )
                    : _domainMismatch
                    ? GemiSectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        children: [
                          Text(
                            widget.animeOnly
                                ? '${widget.site.name} 未提供动漫/番剧分类'
                                : '${widget.site.name} 仅包含动漫/番剧分类',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.animeOnly
                                ? '可切换至其他番剧源，或前往影视域浏览该源的电影与剧集。'
                                : '可前往番剧域浏览该源的全部动漫与番剧内容。',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: widget.switchToOtherDomain,
                                icon: Icon(
                                  widget.animeOnly
                                      ? FLucideIcons.clapperboard
                                      : FLucideIcons.tv,
                                  size: 15,
                                ),
                                label: Text(
                                  widget.animeOnly ? '前往影视索引' : '前往番剧索引',
                                ),
                              ),
                              if (widget.hasMultipleSources)
                                OutlinedButton.icon(
                                  onPressed: widget.switchSource,
                                  icon: const Icon(
                                    FLucideIcons.chevronsUpDown,
                                    size: 15,
                                  ),
                                  label: Text(
                                    widget.animeOnly ? '切换番剧源' : '切换片源',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      )
                    : _error != null
                    ? Recovery(
                        _error!,
                        retry: () => _fetchNext(manual: true),
                        switchSource: widget.switchSource,
                        switchLabel: widget.animeOnly ? '切换番剧源' : '切换片源',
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
  final Set<String> _seenKeys = <String>{};
  final ScrollController _scroll = ScrollController(keepScrollOffset: false);
  CancelToken? _token;
  int _page = 0;
  int _offset = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _autoPaused = false;
  String? _error;
  String? _loadMoreError;

  bool get _hasRank => widget.site.mangaRule.rankURL.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasRank) _loadFirstPage();
  }

  @override
  void dispose() {
    _token?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadFirstPage({bool preserveExisting = false}) async {
    if (!_hasRank) return;
    _token?.cancel();
    final CancelToken request = CancelToken();
    _token = request;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _autoPaused = false;
      _error = null;
      _loadMoreError = null;
      if (!preserveExisting) {
        _items.clear();
        _seenKeys.clear();
        _page = 0;
        _offset = 0;
        _hasMore = false;
      }
    });
    try {
      final bool useProxy = widget.site.mangaRule.useProxy;
      final Dio dio = useProxy
          ? ref.read(metadataDioProvider)
          : ref.read(macCmsClientProvider).transport;
      final MangaRankPage result = await MangaClient(
        dio: dio,
        sourceKey: widget.site.sourceKey,
        hostHealth: ref.read(mangaHostHealthProvider),
      ).fetchRankPage(
        widget.site.mangaRule,
        page: 1,
        offset: 0,
        cancelToken: request,
      );
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      final Set<String> seen = <String>{};
      final List<MangaSummary> deduped = <MangaSummary>[
        for (final MangaSummary item in result.items)
          if (seen.add(item.itemKey)) item,
      ];
      setState(() {
        _items
          ..clear()
          ..addAll(deduped);
        _seenKeys
          ..clear()
          ..addAll(seen);
        _page = result.page;
        _offset = result.nextOffset;
        _hasMore = result.hasMore;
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

  Future<void> _loadMore({bool manual = false}) async {
    if (!_hasRank || _loading || _loadingMore || !_hasMore) return;
    final CancelToken request = CancelToken();
    _token = request;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
      if (manual) _autoPaused = false;
    });
    try {
      final bool useProxy = widget.site.mangaRule.useProxy;
      final Dio dio = useProxy
          ? ref.read(metadataDioProvider)
          : ref.read(macCmsClientProvider).transport;
      final MangaRankPage result = await MangaClient(
        dio: dio,
        sourceKey: widget.site.sourceKey,
        hostHealth: ref.read(mangaHostHealthProvider),
      ).fetchRankPage(
        widget.site.mangaRule,
        page: _page + 1,
        offset: _offset,
        cancelToken: request,
      );
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      int added = 0;
      for (final MangaSummary item in result.items) {
        if (_seenKeys.add(item.itemKey)) {
          _items.add(item);
          added++;
        }
      }
      setState(() {
        _page = result.page;
        _offset = result.nextOffset;
        _hasMore = result.hasMore;
        _autoPaused = _hasMore && added == 0;
      });
    } catch (e) {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        _loadMoreError = MacCmsClient.safeErrorSummary(e);
      }
    } finally {
      if (mounted && !request.isCancelled && identical(_token, request)) {
        setState(() => _loadingMore = false);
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
            _loadFirstPage(preserveExisting: _items.isNotEmpty);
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

    final Widget scrollView = NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification event) {
        if (_hasRank &&
            _hasMore &&
            !_loading &&
            !_loadingMore &&
            !_autoPaused &&
            _loadMoreError == null &&
            approachingCatalogEnd(event)) {
          _loadMore();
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
                    retry: () => _loadFirstPage(preserveExisting: true),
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
                        retry: _loadFirstPage,
                        switchSource: widget.switchSource,
                        switchLabel: '切换漫画源',
                      )
                    : _loading
                    ? const CatalogLoading('正在加载漫画榜')
                    : _loadingMore
                    ? const CatalogLoading('正在加载更多漫画')
                    : _loadMoreError != null
                    ? Recovery(
                        '继续加载失败：$_loadMoreError',
                        retry: () => _loadMore(manual: true),
                        switchSource: widget.switchSource,
                        switchLabel: '切换漫画源',
                      )
                    : _hasMore
                    ? Center(
                        child: TextButton.icon(
                          key: const Key('browse-manga-load-more'),
                          onPressed: () => _loadMore(manual: true),
                          icon: const Icon(FLucideIcons.chevronDown, size: 15),
                          label: Text(_autoPaused ? '尝试加载下一页' : '继续浏览'),
                        ),
                      )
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
      ),
    );

    if (!_hasRank) return scrollView;
    return RefreshIndicator(
      onRefresh: () => _loadFirstPage(preserveExisting: _items.isNotEmpty),
      child: scrollView,
    );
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
