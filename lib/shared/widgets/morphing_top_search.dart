import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/media_domain.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import 'catalog.dart';
import 'expressive_buttons.dart';
import 'floating_glass_dock.dart';
import 'gemi_surfaces.dart';
import 'gemi_toast.dart';
import 'shimmer_skeleton.dart';
import 'source_import_sheet.dart';

enum SearchDomain {
  cinema('影视'),
  anime('番剧'),
  manga('漫画');

  const SearchDomain(this.label);

  final String label;

  MediaDomain get mediaDomain => switch (this) {
    SearchDomain.cinema => MediaDomain.cinema,
    SearchDomain.anime => MediaDomain.anime,
    SearchDomain.manga => MediaDomain.manga,
  };
}

class MorphingTopSearchController extends ValueNotifier<bool> {
  MorphingTopSearchController() : super(false);
  String keyword = '';
  bool autoSearch = false;
  SearchDomain? requestedDomain;

  void open({SearchDomain? domain}) =>
      openWithQuery('', autoSearch: false, domain: domain);

  void openWithQuery(
    String keyword, {
    bool autoSearch = true,
    SearchDomain? domain,
  }) {
    this.keyword = keyword.trim();
    this.autoSearch = autoSearch;
    requestedDomain = domain;
    if (value) {
      notifyListeners();
    } else {
      value = true;
    }
  }

  void close() => value = false;
}

class MorphingTopSearchOverlay extends ConsumerStatefulWidget {
  const MorphingTopSearchOverlay({super.key, required this.controller});
  final MorphingTopSearchController controller;
  @override
  ConsumerState<MorphingTopSearchOverlay> createState() =>
      _MorphingTopSearchOverlayState();
}

class _MorphingTopSearchOverlayState
    extends ConsumerState<MorphingTopSearchOverlay> {
  final input = TextEditingController();
  final FocusNode overlayFocus = FocusNode();
  final FocusNode inputFocus = FocusNode();
  FocusNode? _previousFocus;
  String query = '';
  SearchDomain domain = SearchDomain.cinema;
  final List<String> _recent = [];
  final hits = <SearchHit>[];
  final mangaHits = <MangaSummary>[];
  int failures = 0;
  int done = 0, total = 0;
  StreamSubscription<SourceSearchEvent>? subscription;
  StreamSubscription<List<MangaSummary>?>? mangaSubscription;

  int _browseJumpNonce = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_visibility);
  }

  SearchDomain _defaultDomain() {
    final List<ManagedSource> sites = ref.read(importedSourcesProvider);
    final GemiNekoChannel channel = ref.read(activeChannelProvider);
    bool hasEnabled(SearchDomain d) => _sourcesForDomain(sites, d).isNotEmpty;

    if (widget.controller.autoSearch) {
      final SearchDomain preferred = channel == GemiNekoChannel.anime
          ? SearchDomain.anime
          : SearchDomain.cinema;
      if (hasEnabled(preferred)) return preferred;
      final SearchDomain alt = preferred == SearchDomain.anime
          ? SearchDomain.cinema
          : SearchDomain.anime;
      if (hasEnabled(alt)) return alt;
      return preferred;
    }

    // 只有单一类型源时，手动搜索直接落到该类型。
    if (sites.isNotEmpty && sites.every((s) => s.site.isManga)) {
      return SearchDomain.manga;
    }
    if (sites.isNotEmpty && sites.every((s) => s.site.isKazumi)) {
      return SearchDomain.anime;
    }
    final SearchDomain channelPreferred = switch (channel) {
      GemiNekoChannel.manga => SearchDomain.manga,
      GemiNekoChannel.anime => SearchDomain.anime,
      GemiNekoChannel.cinema => SearchDomain.cinema,
    };
    if (hasEnabled(channelPreferred)) return channelPreferred;
    for (final SearchDomain candidate in SearchDomain.values) {
      if (hasEnabled(candidate)) return candidate;
    }
    if (channelPreferred == SearchDomain.manga &&
        sites.any((s) => s.site.isManga)) {
      return SearchDomain.manga;
    }
    return sites.any((s) => !s.site.isManga && !s.site.isKazumi)
        ? SearchDomain.cinema
        : SearchDomain.anime;
  }

  List<ParsedSourceSite> _sourcesForDomain(
    List<ManagedSource> sites,
    SearchDomain target,
  ) => sites
      .where(
        (ManagedSource s) =>
            s.enabled &&
            switch (target) {
              SearchDomain.cinema => !s.site.isManga && !s.site.isKazumi,
              SearchDomain.anime => !s.site.isManga,
              SearchDomain.manga => s.site.isManga,
            },
      )
      .map((ManagedSource s) => s.site)
      .toList();

  String get _hintText => switch (domain) {
    SearchDomain.cinema => '搜影视或匹配本地源',
    SearchDomain.anime => '搜番剧或匹配本地源',
    SearchDomain.manga => '搜索漫画名称或匹配漫画源',
  };

  void _visibility() {
    clear();
    if (!widget.controller.value) {
      if (overlayFocus.hasFocus) overlayFocus.unfocus();
      if (inputFocus.hasFocus) inputFocus.unfocus();
      final FocusNode? restore = _previousFocus;
      _previousFocus = null;
      if (restore != null &&
          restore.canRequestFocus &&
          restore.context != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !widget.controller.value &&
              restore.canRequestFocus &&
              restore.context != null) {
            restore.requestFocus();
          }
        });
      }
      return;
    }
    final FocusNode? currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus != null &&
        currentFocus != overlayFocus &&
        currentFocus != inputFocus) {
      _previousFocus = currentFocus;
    }
    domain = widget.controller.requestedDomain ?? _defaultDomain();
    query = widget.controller.keyword;
    input.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    if (widget.controller.autoSearch) {
      // 日历/TMDB 自动搜片时聚焦覆盖层本身，既不弹移动端软键盘，又能确保桌面 Esc 立即关闭。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) overlayFocus.requestFocus();
      });
      search();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) inputFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_visibility);
    _previousFocus = null;
    input.dispose();
    overlayFocus.dispose();
    inputFocus.dispose();
    clear();
    super.dispose();
  }

  void clear() {
    subscription?.cancel();
    subscription = null;
    mangaSubscription?.cancel();
    mangaSubscription = null;
    done = total = 0;
    hits.clear();
    mangaHits.clear();
    failures = 0;
  }

  void _switchDomain(SearchDomain next) {
    if (domain == next) return;
    setState(() {
      domain = next;
      clear();
    });
    if (query.isNotEmpty) search();
  }

  void search() {
    if (query.isEmpty) return;
    final SearchDomain activeDomain = domain;
    final List<ParsedSourceSite> sources = _sourcesForDomain(
      ref.read(importedSourcesProvider),
      activeDomain,
    );
    if (sources.isEmpty) return;
    if (inputFocus.hasFocus) inputFocus.unfocus();
    overlayFocus.requestFocus();
    setState(() {
      clear();
      _recent.remove(query);
      _recent.insert(0, query);
      if (_recent.length > 10) _recent.removeLast();
      total = sources.length;
    });
    if (activeDomain == SearchDomain.manga) {
      _searchManga(sources);
      return;
    }
    final Map<String, bool> kazumiByKey = <String, bool>{
      for (final ParsedSourceSite s in sources) s.sourceKey: s.isKazumi,
    };
    final MediaDomain targetMedia = activeDomain.mediaDomain;
    subscription = ref
        .read(cinemaAggregatorProvider)
        .searchStream(sources, query)
        .listen((event) {
          if (!mounted) return;
          final Iterable<SearchHit> matched = event.hits.where(
            (SearchHit hit) => matchesVodSearchDomain(
              domain: targetMedia,
              isKazumiSource: kazumiByKey[hit.sourceKey] ?? false,
              typeName: hit.typeName,
            ),
          );
          setState(() {
            done++;
            hits.addAll(matched);
            if (event.status.status != 'OK') failures++;
          });
        });
  }

  void _searchManga(List<ParsedSourceSite> sources) {
    final Dio directDio = ref.read(macCmsClientProvider).transport;
    final Dio proxyDio = ref.read(metadataDioProvider);
    final Set<String> seen = <String>{};
    mangaSubscription =
        concurrentSources<List<MangaSummary>?>(sources, (
          ParsedSourceSite site,
          CancelToken token,
        ) async {
          try {
            final Dio dio = site.mangaRule.useProxy ? proxyDio : directDio;
            return await MangaClient(
              dio: dio,
              sourceKey: site.sourceKey,
              hostHealth: ref.read(mangaHostHealthProvider),
            ).search(site.mangaRule, query, cancelToken: token);
          } catch (_) {
            return null;
          }
        }, maxConcurrency: 4).listen((List<MangaSummary>? batch) {
          if (!mounted) return;
          setState(() {
            done++;
            if (batch == null) {
              failures++;
            } else {
              for (final MangaSummary item in batch) {
                if (seen.add(item.itemKey)) {
                  mangaHits.add(item);
                }
              }
            }
          });
        });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.controller,
    builder: (context, open, child) {
      final bool wide = MediaQuery.sizeOf(context).width >= 840;
      return ExcludeFocus(
        excluding: wide && !open,
        child: FocusScope(
          canRequestFocus: open || !wide,
          skipTraversal: wide && !open,
          child: PopScope(
            canPop: !open,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) widget.controller.close();
            },
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape):
                    widget.controller.close,
              },
              child: Focus(
                focusNode: overlayFocus,
                canRequestFocus: open,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final double mobileWidth = (box.maxWidth - 28).clamp(
                      40,
                      620,
                    );
                    final double desktopWidth = (box.maxWidth - 48).clamp(
                      320,
                      620,
                    );
                return Stack(
                  children: [
                    Positioned.fill(
                      key: const ValueKey<String>('search-backdrop'),
                      child: IgnorePointer(
                        ignoring: !open,
                        child: AnimatedOpacity(
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.fast,
                          ),
                          curve: GemiNekoMotion.smoothOut,
                          opacity: open ? 1 : 0,
                          child: GestureDetector(
                            onTap: widget.controller.close,
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (wide) ...[
                      // 桌面端 cmdk 命令面板：高频瞬开居中呈现，避免横跨整屏的拖沓形变。
                      if (open)
                        Align(
                          alignment: const Alignment(0, -0.78),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: desktopWidth,
                              maxHeight: (box.maxHeight - 84).clamp(
                                180,
                                680,
                              ),
                            ),
                            child: TweenAnimationBuilder<double>(
                              duration: GemiNekoMotion.resolve(
                                context,
                                const Duration(milliseconds: 120),
                              ),
                              curve: GemiNekoMotion.smoothOut,
                              tween: Tween<double>(begin: 0, end: 1),
                              builder: (context, t, child) => Opacity(
                                opacity: t,
                                child: Transform.scale(
                                  scale: 0.98 + 0.02 * t,
                                  child: child,
                                ),
                              ),
                              child: Material(
                                key: const ValueKey<String>(
                                  'morphing-search-container',
                                ),
                                color: context.gemiColors.elevatedSurface,
                                surfaceTintColor: Colors.transparent,
                                elevation: 22,
                                shadowColor: Colors.black.withValues(
                                  alpha: 0.36,
                                ),
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: context.gemiColors.glassBorder,
                                    width: 0.8,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      child: TextField(
                                        controller: input,
                                        focusNode: inputFocus,
                                        autofocus: !widget.controller.autoSearch,
                                        textInputAction: TextInputAction.search,
                                        onSubmitted: (_) => search(),
                                        onChanged: (String text) => setState(() {
                                          clear();
                                          query = text.trim();
                                        }),
                                        decoration: InputDecoration(
                                          filled: false,
                                          hintText: _hintText,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                vertical: 14,
                                              ),
                                          prefixIcon: const Icon(
                                            FLucideIcons.search,
                                            size: 17,
                                          ),
                                          suffixIcon: IconButton(
                                            tooltip: '关闭搜索',
                                            onPressed: widget.controller.close,
                                            icon: const Icon(
                                              FLucideIcons.x,
                                              size: 16,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Flexible(
                                      child: KeyedSubtree(
                                        key: const ValueKey<String>(
                                          'search-results',
                                        ),
                                        child: Consumer(
                                          builder: (context, ref, _) =>
                                              matches(ref),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ] else ...[
                      // 手机窄屏：右上角轻盈 40×40 液态玻璃搜索球，点按原地向左平滑展开。
                      Positioned(
                        key: const ValueKey<String>('search-bar'),
                        right: 14,
                        top: 10,
                        child: AnimatedContainer(
                          key: const ValueKey<String>(
                            'morphing-search-container',
                          ),
                          width: open ? mobileWidth : 40,
                          height: open ? 44 : 40,
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.medium,
                          ),
                          curve: GemiNekoMotion.smoothOut,
                          child: GlassPanel(
                            radius: open ? 14 : 20,
                            blurSigma: 14,
                            elevated: true,
                            child: open
                                ? OverflowBox(
                                    alignment: Alignment.centerRight,
                                    minWidth: mobileWidth,
                                    maxWidth: mobileWidth,
                                    child: TextField(
                                      controller: input,
                                      focusNode: inputFocus,
                                      autofocus: !widget.controller.autoSearch,
                                      textInputAction: TextInputAction.search,
                                      onSubmitted: (_) => search(),
                                      onChanged: (String text) => setState(() {
                                        clear();
                                        query = text.trim();
                                      }),
                                      decoration: InputDecoration(
                                        filled: false,
                                        hintText: _hintText,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              vertical: 11,
                                            ),
                                        prefixIcon: const Icon(
                                          FLucideIcons.search,
                                          size: 17,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: '关闭搜索',
                                          onPressed: widget.controller.close,
                                          icon: const Icon(
                                            FLucideIcons.x,
                                            size: 16,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : IconButton(
                                    tooltip: '搜索',
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      FLucideIcons.search,
                                      size: 18,
                                    ),
                                    onPressed: widget.controller.open,
                                  ),
                          ),
                        ),
                      ),
                      if (open && box.maxHeight > 84)
                        Positioned(
                          key: const ValueKey<String>('search-results'),
                          top: 62,
                          right: 14,
                          width: mobileWidth,
                          child: TweenAnimationBuilder<double>(
                            duration: GemiNekoMotion.resolve(
                              context,
                              GemiNekoMotion.fast,
                            ),
                            curve: GemiNekoMotion.smoothOut,
                            tween: Tween(begin: 0, end: 1),
                            builder: (context, t, child) => Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, 10 * (1 - t)),
                                child: child,
                              ),
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: box.maxHeight - 76,
                              ),
                              child: Material(
                                color: context.gemiColors.elevatedSurface,
                                surfaceTintColor: Colors.transparent,
                                elevation: 16,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: context.gemiColors.glassBorder,
                                    width: 0.75,
                                  ),
                                ),
                                child: Consumer(
                                  builder: (context, ref, _) => matches(ref),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
      ),
      );
    },
  );

  Widget matches(WidgetRef ref) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final bool hasMangaSites = sites.any((s) => s.site.isManga);
    final bool hasMacCmsSites = sites.any(
      (s) => !s.site.isManga && !s.site.isKazumi,
    );
    final bool hasAnimeSites =
        hasMacCmsSites || sites.any((s) => s.site.isKazumi);
    final List<SearchDomain> availableDomains = <SearchDomain>[
      if (hasMacCmsSites || domain == SearchDomain.cinema) SearchDomain.cinema,
      if (hasAnimeSites || domain == SearchDomain.anime) SearchDomain.anime,
      if (hasMangaSites || domain == SearchDomain.manga) SearchDomain.manga,
    ];
    final bool canSearch = _sourcesForDomain(sites, domain).isNotEmpty;
    final String keyword = query.toLowerCase();
    final Iterable<ManagedSource> filtered = sites.where(
      (s) =>
          s.site.name.toLowerCase().contains(keyword) ||
          s.site.sourceKey.toLowerCase().contains(keyword),
    );
    final List<ClusteredSearchItem> clusters = ref
        .watch(cinemaAggregatorProvider)
        .clusterHits(hits);
    final Dio directDio = ref.watch(macCmsClientProvider).transport;
    final Dio proxyDio = ref.watch(metadataDioProvider);
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        if (availableDomains.length > 1) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: availableDomains.length == 3 ? 276 : 210,
              ),
              child: SpringSegments(
                labels: [for (final SearchDomain d in availableDomains) d.label],
                index: availableDomains.contains(domain)
                    ? availableDomains.indexOf(domain)
                    : 0,
                onChanged: (int index) =>
                    _switchDomain(availableDomains[index]),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (sites.isEmpty) ...[
          Text('尚未导入外部片源', style: text.titleSmall),
          const SizedBox(height: 6),
          Text('导入订阅后即可并发搜索影视、番剧与漫画。', style: text.bodySmall),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              widget.controller.close();
              showSourceImportSheet(context);
            },
            icon: const Icon(FLucideIcons.plus, size: 16),
            label: const Text('导入外部片源'),
          ),
        ] else if (query.isEmpty) ...[
          Row(
            children: [
              Expanded(child: Text('最近搜索', style: text.titleSmall)),
              if (_recent.isNotEmpty)
                TextButton(
                  onPressed: () => setState(_recent.clear),
                  child: const Text('清空历史'),
                ),
            ],
          ),
          if (_recent.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('暂无搜索历史，输入名称可搜索作品或直达本地片源。', style: text.bodySmall),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final String term in _recent)
                  InputChip(
                    label: Text(
                      term,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () =>
                        widget.controller.openWithQuery(term, domain: domain),
                    deleteButtonTooltipMessage: '删除搜索历史「$term」',
                    onDeleted: () => setState(() => _recent.remove(term)),
                  ),
              ],
            ),
        ] else if (total > 0) ...[
          Row(
            children: [
              Text(
                '$done / $total 源',
                style: text.bodySmall?.copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: done / total,
                    minHeight: 3.5,
                    backgroundColor: gemi.subtleSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (domain == SearchDomain.manga) ...[
            if (done < total && mangaHits.isEmpty) const SearchListSkeleton(),
            if (done == total && mangaHits.isEmpty)
              failures == total
                  ? Row(
                      children: [
                        const Expanded(child: Text('漫画源暂时无响应，请稍后重试')),
                        TextButton(onPressed: search, child: const Text('重试')),
                      ],
                    )
                  : const Text('没有找到匹配漫画'),
            for (final MangaSummary item in mangaHits)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultRow(
                  title: item.title,
                  subtitle: item.author.isEmpty
                      ? item.sourceName
                      : '${item.author} · ${item.sourceName}',
                  cover: Cover(
                    item.coverUrl,
                    radius: 10,
                    placeholderIcon: Icons.menu_book_outlined,
                    dio: item.useProxy ? proxyDio : directDio,
                    proxyKey: item.useProxy && prefs.proxySplitEnabled
                        ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
                        : 'manga-cover',
                    headers: item.headers,
                  ),
                  badge: '漫画',
                  onTap: () {
                    widget.controller.close();
                    context.push(
                      Uri(
                        pathSegments: [
                          '',
                          'manga',
                          'detail',
                          item.sourceKey,
                          item.mangaId,
                        ],
                      ).toString(),
                    );
                  },
                ),
              ),
          ] else ...[
            if (done < total && hits.isEmpty) const SearchListSkeleton(),
            if (done == total && hits.isEmpty)
              failures == total
                  ? Row(
                      children: [
                        Expanded(
                          child: Text(
                            domain == SearchDomain.anime
                                ? '番剧源暂时无响应，请稍后重试'
                                : '片源暂时无响应，请稍后重试',
                          ),
                        ),
                        TextButton(onPressed: search, child: const Text('重试')),
                      ],
                    )
                  : Text(
                      domain == SearchDomain.anime
                          ? '没有找到匹配番剧'
                          : '没有找到匹配影视作品',
                    ),
            for (final ClusteredSearchItem cluster in clusters)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultRow(
                  title: cluster.primary.title,
                  subtitle: [
                    cluster.primary.year,
                    cluster.primary.typeName,
                    cluster.primary.remarks,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  cover: Cover(cluster.primary.cover, radius: 10),
                  badge: '${cluster.hits.length} 源',
                  onTap: () {
                    final MediaDomain entryDomain =
                        detectExplicitVodDomain(
                          isKazumiSource: sites.any(
                            (ManagedSource s) =>
                                s.site.sourceKey == cluster.primary.sourceKey &&
                                s.site.isKazumi,
                          ),
                          typeName: cluster.primary.typeName,
                        ) ??
                        domain.mediaDomain;
                    widget.controller.close();
                    openDetail(
                      context,
                      cluster.primary.sourceKey,
                      cluster.primary.vodId,
                      alternatives: cluster.hits,
                      domain: entryDomain,
                    );
                  },
                ),
              ),
          ],
        ] else ...[
          if (canSearch)
            FilledButton.icon(
              onPressed: search,
              icon: const Icon(FLucideIcons.search, size: 15),
              label: Text(switch (domain) {
                SearchDomain.cinema => '全源并发搜影视',
                SearchDomain.anime => '全源并发搜番剧',
                SearchDomain.manga => '全源并发搜漫画',
              }),
            )
          else
            Text(switch (domain) {
              SearchDomain.manga => '暂无已启用漫画源，可在设置或发现页导入。',
              SearchDomain.anime => '暂无已启用番剧源或影视综合源。',
              SearchDomain.cinema => '暂无已启用影视片源。',
            }, style: text.bodySmall),
          const SizedBox(height: 14),
          Text('本地片源', style: text.labelLarge),
          const SizedBox(height: 6),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('未找到匹配片源', style: text.bodySmall),
            ),
          for (final ManagedSource source in filtered)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                widget.controller.close();
                if (!source.enabled) {
                  showGemiToast(
                    context,
                    '${source.site.name} 已停用，请在设置中启用。',
                    actionLabel: '设置',
                    onAction: () => context.go('/settings'),
                  );
                  return;
                }
                final MediaDomain targetDomain = source.site.isManga
                    ? MediaDomain.manga
                    : source.site.isKazumi
                    ? MediaDomain.anime
                    : domain == SearchDomain.anime
                    ? MediaDomain.anime
                    : MediaDomain.cinema;
                context.go(
                  '/browse',
                  extra: (
                    sourceKey: source.site.sourceKey,
                    nonce: ++_browseJumpNonce,
                    domain: targetDomain,
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      source.site.isManga
                          ? FLucideIcons.bookOpen
                          : source.site.isKazumi
                          ? FLucideIcons.tv
                          : FLucideIcons.hardDrive,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            source.site.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                          Text(
                            source.site.sourceKey,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GemiMediaBadge(
                      source.enabled ? '已启用' : '已停用',
                      accent: source.enabled,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.badge,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget cover;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return Material(
      color: gemi.elevatedSurface.withValues(alpha: 0.72),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: gemi.glassBorder.withValues(alpha: 0.55),
          width: 0.7,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 42, child: cover),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GemiMediaBadge(badge, accent: true),
            ],
          ),
        ),
      ),
    );
  }
}
