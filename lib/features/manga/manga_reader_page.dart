/// 声明式漫画双端阅读器：支持条漫长滑、单页（左到右 / 日漫右到左）、双页与双页首页单排（左到右 / 日漫右到左），
/// 含双指缩放、点击热区、桌面快捷键与滚轮翻页、章节切换、中缝无缝拼接与原创本地矢量演示页（零外链）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../core/manga_reading_mode.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/manga/manga_client.dart';
import '../../protocols/manga/manga_rule.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/proxied_image.dart';

class MangaReaderLaunchArgs {
  const MangaReaderLaunchArgs({
    this.detail,
    this.rule,
    this.chapterIndex = 0,
    this.initialPage = 0,
    this.demo = false,
  });

  const MangaReaderLaunchArgs.demo()
    : detail = null,
      rule = null,
      chapterIndex = 0,
      initialPage = 0,
      demo = true;

  final MangaDetail? detail;
  final MangaSourceRule? rule;
  final int chapterIndex;
  final int initialPage;
  final bool demo;
}

/// 纯函数：将页面索引按当前阅读模式编排为展示页组（支持单页、双页与首页单排双页）。
List<List<int>> buildMangaSpreads(int totalPages, MangaReadingMode mode) {
  if (totalPages <= 0) return const <List<int>>[];
  if (!mode.isDouble) {
    return <List<int>>[
      for (int i = 0; i < totalPages; i++) <int>[i],
    ];
  }
  final List<List<int>> spreads = <List<int>>[];
  int i = 0;
  if (mode.hasSingleCover) {
    spreads.add(<int>[0]);
    i = 1;
  }
  while (i < totalPages) {
    if (i + 1 < totalPages) {
      spreads.add(<int>[i, i + 1]);
    } else {
      spreads.add(<int>[i]);
    }
    i += 2;
  }
  return spreads;
}

/// 纯函数：将单个页组转换为屏幕从左到右的绘制顺序（日漫 RTL 时先读页在右、后读页在左）。
List<int> orderSpreadForDisplay(List<int> spread, MangaReadingMode mode) {
  if (mode.isRtl && spread.length == 2) {
    return <int>[spread[1], spread[0]];
  }
  return spread;
}

class _MangaScrollBehavior extends MaterialScrollBehavior {
  const _MangaScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

class MangaReaderPage extends ConsumerStatefulWidget {
  const MangaReaderPage({super.key, this.args});

  final MangaReaderLaunchArgs? args;

  @override
  ConsumerState<MangaReaderPage> createState() => _MangaReaderPageState();
}

class _MangaReaderPageState extends ConsumerState<MangaReaderPage> {
  late final MangaReaderLaunchArgs _args =
      widget.args ?? const MangaReaderLaunchArgs.demo();
  late int _chapterIndex = _args.chapterIndex;
  late int _currentPage = _args.initialPage;
  bool _hudVisible = true;
  bool _loading = false;
  String? _error;
  List<MangaPageImage> _pages = const <MangaPageImage>[];
  CancelToken? _token;
  final Map<int, int> _retrySeeds = <int, int>{};
  final Set<String> _precachedKeys = <String>{};
  DateTime _lastWheelAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _preferredRtl = true;

  PageController? _pageController;
  final ScrollController _webtoonController = ScrollController();

  static const int _demoPageCount = 6;
  static const _MangaScrollBehavior _scrollBehavior = _MangaScrollBehavior();

  bool get _isDemo => _args.demo || _args.detail == null || _args.rule == null;
  int get _totalPages => _isDemo ? _demoPageCount : _pages.length;

  String get _bookTitle => _isDemo ? '月下分镜 · 阅读器交互演示' : _args.detail!.title;

  String get _chapterTitle {
    if (_isDemo) return '第 1 话 · 离线矢量样页';
    final List<MangaChapter> chapters = _args.detail!.chapters;
    if (_chapterIndex < 0 || _chapterIndex >= chapters.length) return '';
    return chapters[_chapterIndex].title;
  }

  @override
  void initState() {
    super.initState();
    final MangaReadingMode initialMode = ref
        .read(playerPrefsProvider)
        .mangaReadingMode;
    if (!initialMode.isWebtoon) {
      _preferredRtl = initialMode.isRtl;
    }
    _webtoonController.addListener(_onWebtoonScroll);
    if (!_isDemo) {
      _loadChapter(_chapterIndex, initialPage: _args.initialPage);
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    _pageController?.dispose();
    _webtoonController.removeListener(_onWebtoonScroll);
    _webtoonController.dispose();
    super.dispose();
  }

  void _ensurePageController(MangaReadingMode mode) {
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    final int targetSpread = spreads.isEmpty
        ? 0
        : _spreadIndexForPage(spreads, _currentPage);
    _pageController ??= PageController(initialPage: targetSpread);
  }

  int _spreadIndexForPage(List<List<int>> spreads, int page) {
    final int idx = spreads.indexWhere((List<int> s) => s.contains(page));
    return idx < 0 ? 0 : idx;
  }

  String _pageRangeLabel(MangaReadingMode mode) {
    if (_totalPages <= 0) return '0 / 0';
    if (!mode.isDouble) return '${_currentPage + 1} / $_totalPages';
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    if (spreads.isEmpty) return '${_currentPage + 1} / $_totalPages';
    final List<int> pair = spreads[_spreadIndexForPage(spreads, _currentPage)];
    if (pair.length == 2) {
      return '${pair.first + 1}-${pair.last + 1} / $_totalPages';
    }
    return '${pair.first + 1} / $_totalPages';
  }

  void _precacheAhead() {
    if (_isDemo || !mounted || _pages.isEmpty) return;
    final PlayerAndNetworkPrefs prefs = ref.read(playerPrefsProvider);
    final int end = math.min(_pages.length - 1, _currentPage + 2);
    for (int i = _currentPage + 1; i <= end; i++) {
      final MangaPageImage page = _pages[i];
      final String cacheId = '$_chapterIndex:$i:${page.url}';
      if (!_precachedKeys.add(cacheId)) continue;
      final Dio dio = page.useProxy
          ? ref.read(metadataDioProvider)
          : ref.read(macCmsClientProvider).transport;
      final String proxyTag = page.useProxy && prefs.proxySplitEnabled
          ? 'manga-proxy-${prefs.metadataProxyUrl}-0'
          : 'manga-0';
      unawaited(
        precacheImage(
          DioNetworkImage(
            page.url,
            dio: dio,
            proxyKey: proxyTag,
            headers: page.headers,
          ),
          context,
          onError: (_, _) => _precachedKeys.remove(cacheId),
        ),
      );
    }
  }

  Future<void> _loadChapter(int chapterIndex, {int initialPage = 0}) async {
    if (_isDemo) return;
    final MangaDetail detail = _args.detail!;
    if (chapterIndex < 0 || chapterIndex >= detail.chapters.length) return;
    _token?.cancel();
    final CancelToken request = CancelToken();
    _token = request;
    setState(() {
      _chapterIndex = chapterIndex;
      _currentPage = initialPage;
      _loading = true;
      _error = null;
      _pages = const <MangaPageImage>[];
      _retrySeeds.clear();
      _precachedKeys.clear();
    });
    try {
      final MangaSourceRule rule = _args.rule!;
      final MangaClient client = MangaClient(
        dio: rule.useProxy
            ? ref.read(metadataDioProvider)
            : ref.read(macCmsClientProvider).transport,
        sourceKey: detail.sourceKey,
      );
      final List<MangaPageImage> loaded = await client.fetchChapterPages(
        rule,
        detail.chapters[chapterIndex].url,
        cancelToken: request,
      );
      if (request.isCancelled || !mounted) return;
      final int clampedPage = initialPage.clamp(
        0,
        math.max(0, loaded.length - 1),
      );
      setState(() {
        _pages = loaded;
        _currentPage = clampedPage;
        _loading = false;
      });
      _resetControllersToPage(clampedPage);
      _persistProgress();
      _precacheAhead();
    } catch (e) {
      if (!request.isCancelled && mounted) {
        setState(() {
          _loading = false;
          _error = MacCmsClient.safeErrorSummary(e);
        });
      }
    }
  }

  void _resetControllersToPage(int page) {
    final MangaReadingMode mode = ref.read(playerPrefsProvider).mangaReadingMode;
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    final int spreadIdx = _spreadIndexForPage(spreads, page);
    _pageController?.dispose();
    _pageController = PageController(initialPage: spreadIdx);
    if (_webtoonController.hasClients) {
      _webtoonController.jumpTo(0);
    }
  }

  void _onWebtoonScroll() {
    if (!_webtoonController.hasClients || _totalPages <= 1) return;
    final double maxExtent = _webtoonController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final double ratio = (_webtoonController.offset / maxExtent).clamp(
      0.0,
      1.0,
    );
    final int estimated = (ratio * (_totalPages - 1)).round();
    if (estimated != _currentPage) {
      setState(() => _currentPage = estimated);
      _persistProgress();
      _precacheAhead();
    }
  }

  void _persistProgress() {
    if (_isDemo || _totalPages <= 0) return;
    final MangaDetail detail = _args.detail!;
    if (_chapterIndex < 0 || _chapterIndex >= detail.chapters.length) return;
    final MangaChapter chapter = detail.chapters[_chapterIndex];
    ref
        .read(watchHistoryProvider.notifier)
        .saveIfMounted(
          WatchProgressData(
            itemKey: detail.itemKey,
            sourceKey: detail.sourceKey,
            vodId: detail.mangaId,
            title: detail.title,
            coverUrl: detail.coverUrl,
            lineIndex: 0,
            episodeOrdinal: chapter.ordinal,
            episodeLabel: chapter.title,
            positionMs: _currentPage + 1,
            durationMs: _totalPages,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }

  void _jumpToPage(int page, MangaReadingMode mode) {
    if (_totalPages <= 0) return;
    final int clamped = page.clamp(0, _totalPages - 1);
    setState(() => _currentPage = clamped);
    _persistProgress();
    _precacheAhead();
    if (mode.isWebtoon) {
      if (_webtoonController.hasClients && _totalPages > 1) {
        final double targetOffset =
            _webtoonController.position.maxScrollExtent *
            (clamped / (_totalPages - 1));
        _webtoonController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
      final int targetSpread = _spreadIndexForPage(spreads, clamped);
      if (_pageController != null && _pageController!.hasClients) {
        _pageController!.animateToPage(
          targetSpread,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _stepPage(int delta, MangaReadingMode mode) {
    if (_totalPages <= 0) return;
    if (mode.isWebtoon) {
      _jumpToPage(_currentPage + delta, mode);
      return;
    }
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    final int currentSpread = _spreadIndexForPage(spreads, _currentPage);
    final int nextSpread = (currentSpread + delta).clamp(0, spreads.length - 1);
    if (nextSpread != currentSpread) {
      _jumpToPage(spreads[nextSpread].first, mode);
    } else if (delta > 0 &&
        !_isDemo &&
        _chapterIndex + 1 < _args.detail!.chapters.length) {
      _loadChapter(_chapterIndex + 1);
    } else if (delta < 0 && !_isDemo && _chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1);
    }
  }

  void _setMode(MangaReadingMode next) {
    if (!next.isWebtoon) {
      _preferredRtl = next.isRtl;
    }
    ref.read(playerPrefsProvider.notifier).setMangaReadingMode(next);
    _resetControllersToPage(_currentPage);
    setState(() {});
  }

  void _cycleMode(MangaReadingMode current) {
    final List<MangaReadingMode> all = MangaReadingMode.values;
    _setMode(all[(all.indexOf(current) + 1) % all.length]);
  }

  @override
  Widget build(BuildContext context) {
    final MangaReadingMode mode = ref.watch(
      playerPrefsProvider.select((p) => p.mangaReadingMode),
    );
    _ensurePageController(mode);
    final bool hasPrevChapter = !_isDemo && _chapterIndex > 0;
    final bool hasNextChapter =
        !_isDemo && _chapterIndex + 1 < _args.detail!.chapters.length;

    final Widget prevChapterBtn = IconButton(
      tooltip: '上一话',
      onPressed: hasPrevChapter ? () => _loadChapter(_chapterIndex - 1) : null,
      icon: Icon(
        mode.isRtl ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
        color: hasPrevChapter ? Colors.white : Colors.white38,
      ),
    );
    final Widget nextChapterBtn = IconButton(
      tooltip: '下一话',
      onPressed: hasNextChapter ? () => _loadChapter(_chapterIndex + 1) : null,
      icon: Icon(
        mode.isRtl ? Icons.skip_previous_rounded : Icons.skip_next_rounded,
        color: hasNextChapter ? Colors.white : Colors.white38,
      ),
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            context.canPop() ? context.pop() : context.go('/discover'),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _stepPage(mode.isRtl ? -1 : 1, mode),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _stepPage(mode.isRtl ? 1 : -1, mode),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _stepPage(1, mode),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _stepPage(-1, mode),
        const SingleActivator(LogicalKeyboardKey.space): () =>
            _stepPage(1, mode),
        const SingleActivator(LogicalKeyboardKey.keyM): () => _cycleMode(mode),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0D12),
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_loading)
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              else if (_error != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _loadChapter(
                            _chapterIndex,
                            initialPage: _currentPage,
                          ),
                          child: const Text('重试加载'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildReaderBody(context, mode),

              // 顶部液态玻璃 HUD
              if (_hudVisible)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                      child: GlassPanel(
                        forceDark: true,
                        radius: 24,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: '返回',
                              icon: const Icon(
                                Icons.arrow_back,
                                color: Colors.white,
                              ),
                              onPressed: () => context.canPop()
                                  ? context.pop()
                                  : context.go('/discover'),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _bookTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '$_chapterTitle · ${mode.label}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!mode.isWebtoon)
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                onPressed: () => _setMode(mode.withRtl(!mode.isRtl)),
                                child: Text(mode.isRtl ? '日漫 右→左' : '左→右'),
                              ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _showModeSheet(context),
                              child: const Text('模式'),
                            ),
                            if (!_isDemo)
                              IconButton(
                                tooltip: '章节目录',
                                icon: const Icon(
                                  Icons.list_rounded,
                                  color: Colors.white,
                                ),
                                onPressed: () => _showChaptersSheet(context),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // 底部液态玻璃进度与翻话栏（日漫 RTL 自动镜像进度条与前后话方位）
              if (_hudVisible && _totalPages > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: GlassPanel(
                        forceDark: true,
                        radius: 24,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              mode.isRtl ? nextChapterBtn : prevChapterBtn,
                              Expanded(
                                child: Directionality(
                                  textDirection: mode.isRtl
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  child: Slider(
                                    value: _currentPage
                                        .clamp(0, math.max(0, _totalPages - 1))
                                        .toDouble(),
                                    min: 0,
                                    max: math.max(1, _totalPages - 1).toDouble(),
                                    divisions: _totalPages > 1
                                        ? _totalPages - 1
                                        : 1,
                                    activeColor: Colors.white,
                                    onChanged: _totalPages > 1
                                        ? (double v) =>
                                              _jumpToPage(v.round(), mode)
                                        : null,
                                  ),
                                ),
                              ),
                              Text(
                                _pageRangeLabel(mode),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              mode.isRtl ? prevChapterBtn : nextChapterBtn,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReaderBody(BuildContext context, MangaReadingMode mode) {
    if (mode.isWebtoon) {
      return GestureDetector(
        key: const Key('manga-reader-stage'),
        behavior: HitTestBehavior.translucent,
        onTap: () => setState(() => _hudVisible = !_hudVisible),
        child: InteractiveViewer(
          minScale: 1.0,
          maxScale: 3.0,
          child: ListView.builder(
            controller: _webtoonController,
            padding: const EdgeInsets.symmetric(vertical: 72),
            itemCount: _totalPages,
            itemBuilder: (context, index) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: _buildPageTile(index, fitWidth: true),
              ),
            ),
          ),
        ),
      );
    }

    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    return Listener(
      onPointerSignal: (PointerSignalEvent event) {
        if (event is! PointerScrollEvent) return;
        final double dy = event.scrollDelta.dy;
        if (dy.abs() < 4) return;
        final DateTime now = DateTime.now();
        if (now.difference(_lastWheelAt) < const Duration(milliseconds: 140)) {
          return;
        }
        _lastWheelAt = now;
        _stepPage(dy > 0 ? 1 : -1, mode);
      },
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          key: const Key('manga-reader-stage'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (TapUpDetails details) {
            final double x = details.localPosition.dx;
            if (x < box.maxWidth * 0.30) {
              _stepPage(mode.isRtl ? 1 : -1, mode);
            } else if (x > box.maxWidth * 0.70) {
              _stepPage(mode.isRtl ? -1 : 1, mode);
            } else {
              setState(() => _hudVisible = !_hudVisible);
            }
          },
          child: ScrollConfiguration(
            behavior: _scrollBehavior,
            child: PageView.builder(
              key: ValueKey<String>(
                'manga-pager-${mode.name}-$_chapterIndex-$_totalPages',
              ),
              controller: _pageController,
              reverse: mode.isRtl,
              itemCount: spreads.length,
              onPageChanged: (int spreadIdx) {
                final int leadPage = spreads[spreadIdx].first;
                if (leadPage != _currentPage) {
                  setState(() => _currentPage = leadPage);
                  _persistProgress();
                  _precacheAhead();
                }
              },
              itemBuilder: (context, spreadIdx) {
                final List<int> ordered = orderSpreadForDisplay(
                  spreads[spreadIdx],
                  mode,
                );
                return InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 3.5,
                  child: Center(
                    child: ordered.length == 2
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: _buildPageTile(
                                  ordered[0],
                                  alignment: Alignment.centerRight,
                                ),
                              ),
                              Expanded(
                                child: _buildPageTile(
                                  ordered[1],
                                  alignment: Alignment.centerLeft,
                                ),
                              ),
                            ],
                          )
                        : _buildPageTile(ordered.single),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageTile(
    int index, {
    bool fitWidth = false,
    Alignment alignment = Alignment.center,
  }) {
    if (_isDemo) {
      return Align(
        alignment: alignment,
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: fitWidth ? 4 : 16,
            horizontal: fitWidth ? 8 : 2,
          ),
          child: AspectRatio(
            aspectRatio: 0.71,
            child: CustomPaint(
              key: ValueKey<String>('demo-manga-page-$index'),
              painter: _DemoComicPagePainter(index),
            ),
          ),
        ),
      );
    }
    final MangaPageImage page = _pages[index];
    final int seed = _retrySeeds[index] ?? 0;
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    final Dio dio = page.useProxy
        ? ref.watch(metadataDioProvider)
        : ref.watch(macCmsClientProvider).transport;
    final String proxyTag = page.useProxy && prefs.proxySplitEnabled
        ? 'manga-proxy-${prefs.metadataProxyUrl}-$seed'
        : 'manga-$seed';
    return Image(
      key: ValueKey<String>('manga-page-${page.url}-$seed'),
      image: DioNetworkImage(
        page.url,
        dio: dio,
        proxyKey: proxyTag,
        headers: page.headers,
      ),
      alignment: alignment,
      fit: fitWidth ? BoxFit.fitWidth : BoxFit.contain,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          height: 320,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Colors.white54),
                const SizedBox(height: 8),
                Text(
                  '第 ${index + 1} 页加载中',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        );
      },
      errorBuilder: (context, _, _) => SizedBox(
        height: 260,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '第 ${index + 1} 页图片加载失败',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => setState(() => _retrySeeds[index] = seed + 1),
                child: const Text('重试本页'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showModeSheet(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (BuildContext sheetContext) => StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setSheetState) {
            final MangaReadingMode active = ref
                .read(playerPrefsProvider)
                .mangaReadingMode;
            void pick(MangaReadingMode next) {
              _setMode(next);
              setSheetState(() {});
            }

            final bool rtl = active.isWebtoon ? _preferredRtl : active.isRtl;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '阅读与翻页模式',
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '翻页方向',
                      style: Theme.of(sheetContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('右到左（日漫）'),
                          selected: !active.isWebtoon && active.isRtl,
                          onSelected: (_) {
                            _preferredRtl = true;
                            pick(
                              active.isWebtoon
                                  ? MangaReadingMode.singleRtl
                                  : active.withRtl(true),
                            );
                          },
                        ),
                        ChoiceChip(
                          label: const Text('左到右（国漫/美漫）'),
                          selected: !active.isWebtoon && !active.isRtl,
                          onSelected: (_) {
                            _preferredRtl = false;
                            pick(
                              active.isWebtoon
                                  ? MangaReadingMode.single
                                  : active.withRtl(false),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '页面布局',
                      style: Theme.of(sheetContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('单页翻页'),
                          selected: active.isSingle,
                          onSelected: (_) => pick(
                            rtl
                                ? MangaReadingMode.singleRtl
                                : MangaReadingMode.single,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('双页对开'),
                          selected: active.isDouble && !active.hasSingleCover,
                          onSelected: (_) => pick(
                            rtl
                                ? MangaReadingMode.doubleRtl
                                : MangaReadingMode.doubleLtr,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('双页 · 首页单排'),
                          selected: active.hasSingleCover,
                          onSelected: (_) => pick(
                            rtl
                                ? MangaReadingMode.doubleCoverRtl
                                : MangaReadingMode.doubleCoverLtr,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('条漫长滑'),
                          selected: active.isWebtoon,
                          onSelected: (_) => pick(MangaReadingMode.webtoon),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      active.isWebtoon
                          ? '条漫模式：上下连续滑动，轻点中央显示或隐藏工具栏。'
                          : rtl
                          ? '日漫右到左：点左侧 / 按 ← / 滚轮下滚 / 向右拖拽 = 下一页；双页先看右页再看左页，底部滑块右→左递增。'
                          : '左到右：点右侧 / 按 → / 滚轮下滚 / 向左拖拽 = 下一页；双页先看左页再看右页。',
                      style: Theme.of(sheetContext).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

  Future<void> _showChaptersSheet(BuildContext context) {
    final List<MangaChapter> chapters = _args.detail!.chapters;
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.65,
          ),
          child: ListView.builder(
            itemCount: chapters.length,
            itemBuilder: (context, i) => ListTile(
              selected: i == _chapterIndex,
              title: Text(chapters[i].title),
              trailing: i == _chapterIndex ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(context);
                _loadChapter(i);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 纯本地原创矢量漫画分镜演示画板（零网络图片、零外部域名）。
class _DemoComicPagePainter extends CustomPainter {
  const _DemoComicPagePainter(this.pageIndex);
  final int pageIndex;

  static const List<Color> _tints = <Color>[
    Color(0xFF1E293B),
    Color(0xFF27223B),
    Color(0xFF1A2E35),
    Color(0xFF2F1E2A),
    Color(0xFF1F2A24),
    Color(0xFF2B241D),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final RRect paper = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    );
    canvas.drawRRect(paper, Paint()..color = const Color(0xFFF6F4EE));

    final double pad = size.width * 0.05;
    final double innerW = size.width - pad * 2;
    final double innerH = size.height - pad * 2;
    final Color accent = _tints[pageIndex % _tints.length];

    // 绘制三格经典漫画分镜框
    final List<Rect> panels = <Rect>[
      Rect.fromLTWH(pad, pad, innerW, innerH * 0.42),
      Rect.fromLTWH(pad, pad + innerH * 0.45, innerW * 0.48, innerH * 0.50),
      Rect.fromLTWH(
        pad + innerW * 0.52,
        pad + innerH * 0.45,
        innerW * 0.48,
        innerH * 0.50,
      ),
    ];
    final Paint stroke = Paint()
      ..color = const Color(0xFF141821)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;

    for (int i = 0; i < panels.length; i++) {
      final Rect r = panels[i];
      canvas.drawRect(
        r,
        Paint()..color = accent.withValues(alpha: i == 0 ? 0.92 : 0.14 + i * 0.08),
      );
      if (i == 0) {
        // 顶部夜空与新月矢量剪影
        canvas.drawCircle(
          Offset(r.right - r.width * 0.22, r.top + r.height * 0.36),
          r.height * 0.22,
          Paint()..color = const Color(0xFFFFE082),
        );
        canvas.drawCircle(
          Offset(r.right - r.width * 0.17, r.top + r.height * 0.32),
          r.height * 0.20,
          Paint()..color = accent,
        );
      }
      canvas.drawRect(r, stroke);
    }

    final TextPainter label = TextPainter(
      text: TextSpan(
        text: 'PAGE ${pageIndex + 1} / 6',
        style: const TextStyle(
          color: Color(0xFF141821),
          fontWeight: FontWeight.w800,
          fontSize: 14,
          letterSpacing: 1.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(
      canvas,
      Offset((size.width - label.width) / 2, size.height - label.height - 6),
    );
    label.dispose();
  }

  @override
  bool shouldRepaint(covariant _DemoComicPagePainter oldDelegate) =>
      oldDelegate.pageIndex != pageIndex;
}
