/// 声明式漫画双端阅读器：支持条漫长滑、单页（左到右 / 日漫右到左）、双页与双页首页单排（左到右 / 日漫右到左），
/// 含双指/双击 2.2x 缩放、点击热区、桌面快捷键与滚轮翻页、沉浸系统栏微角标、章末过渡卡、中缝无缝拼接与原创本地矢量演示页（零外链）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/manga_reading_mode.dart';
import '../../core/media_domain.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/manga/manga_client.dart';
import '../../protocols/manga/manga_rule.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/macos_window_chrome.dart';
import '../../shared/widgets/proxied_image.dart';

class MangaReaderLaunchArgs {
  const MangaReaderLaunchArgs({
    this.detail,
    this.rule,
    this.groupIndex = 0,
    this.chapterIndex = 0,
    this.initialPage = 0,
    this.demo = false,
  });

  const MangaReaderLaunchArgs.demo()
    : detail = null,
      rule = null,
      groupIndex = 0,
      chapterIndex = 0,
      initialPage = 0,
      demo = true;

  final MangaDetail? detail;
  final MangaSourceRule? rule;
  final int groupIndex;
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

/// 纯函数：根据视口内已渲染条漫页的相对纵向区间 `[top, bottom]` 计算当前阅读页码。
///
/// 优先命中视口顶部向下 35% 处的阅读锚线；若锚线落在边距/间隙则取视口内可见高度最大的页；
/// 滚到顶部时锁定第 0 页，滚到底部时优先命中末页。绝不依赖 `maxScrollExtent` 比例估算，
/// 防止未加载条漫异步变高导致页码回跳。
int? resolveWebtoonVisiblePage({
  required double viewportHeight,
  required Map<int, ({double top, double bottom})> itemExtents,
  double anchorFraction = 0.35,
  bool atTop = false,
  bool atBottom = false,
}) {
  if (viewportHeight <= 0 || itemExtents.isEmpty) return null;
  if (atTop && itemExtents.containsKey(0)) {
    final ({double top, double bottom}) first = itemExtents[0]!;
    if (first.bottom > 0) return 0;
  }
  if (atBottom) {
    int? maxVisibleIdx;
    for (final MapEntry<int, ({double top, double bottom})> entry
        in itemExtents.entries) {
      if (entry.value.bottom > 0 && entry.value.top < viewportHeight) {
        if (maxVisibleIdx == null || entry.key > maxVisibleIdx) {
          maxVisibleIdx = entry.key;
        }
      }
    }
    if (maxVisibleIdx != null) return maxVisibleIdx;
  }

  final double anchorY = viewportHeight * anchorFraction.clamp(0.0, 1.0);
  int? anchorMatch;
  for (final MapEntry<int, ({double top, double bottom})> entry
      in itemExtents.entries) {
    if (entry.value.top <= anchorY && entry.value.bottom > anchorY) {
      if (anchorMatch == null || entry.key < anchorMatch) {
        anchorMatch = entry.key;
      }
    }
  }
  if (anchorMatch != null) return anchorMatch;

  int? bestIndex;
  double bestOverlap = 0;
  for (final MapEntry<int, ({double top, double bottom})> entry
      in itemExtents.entries) {
    final double visibleTop = math.max(0.0, entry.value.top);
    final double visibleBottom = math.min(viewportHeight, entry.value.bottom);
    final double overlap = visibleBottom - visibleTop;
    if (overlap > bestOverlap ||
        (overlap == bestOverlap &&
            overlap > 0 &&
            bestIndex != null &&
            entry.key < bestIndex)) {
      bestOverlap = overlap;
      bestIndex = entry.key;
    }
  }
  return bestIndex;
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

enum _Paper {
  black('纯黑', Color(0xFF000000)),
  night('深夜灰', Color(0xFF1A1D24)),
  warm('暖纸色', Color(0xFFF3ECD8));

  const _Paper(this.label, this.color);
  final String label;
  final Color color;
}

// 以当前视口中心为锚点，保留已拖动的阅读位置并限制画布边界。
void _zoomAtCenter(
  TransformationController controller,
  Size viewport,
  double step,
) {
  final double current = controller.value.getMaxScaleOnAxis();
  final double scale = step == 0 ? 1 : (current + step).clamp(1.0, 3.0);
  final Offset center = viewport.center(Offset.zero);
  final Offset origin = center - controller.toScene(center) * scale;
  controller.value = Matrix4.identity()
    ..translateByDouble(
      origin.dx.clamp(viewport.width * (1 - scale), 0.0),
      origin.dy.clamp(viewport.height * (1 - scale), 0.0),
      0,
      1,
    )
    ..scaleByDouble(scale, scale, 1, 1);
}

typedef _ZoomRequest = ({int index, double step});

class MangaReaderPage extends StatelessWidget {
  const MangaReaderPage({super.key, this.args});

  final MangaReaderLaunchArgs? args;

  @override
  Widget build(BuildContext context) => _ReadingSession(
    key: ValueKey((
      args?.detail?.itemKey,
      args?.rule,
      args?.groupIndex,
      args?.chapterIndex,
      args?.initialPage,
    )),
    args: args ?? const MangaReaderLaunchArgs.demo(),
  );
}

// 切换作品时独立销毁旧会话，包括页表、网络请求和所有手势控制器。
class _ReadingSession extends ConsumerStatefulWidget {
  const _ReadingSession({super.key, required this.args});
  final MangaReaderLaunchArgs args;
  @override
  ConsumerState<_ReadingSession> createState() => _MangaReaderPageState();
}

class _MangaReaderPageState extends ConsumerState<_ReadingSession> {
  MangaReaderLaunchArgs get _args => widget.args;
  _Paper _paper = _Paper.black;
  Color get _ink =>
      _paper == _Paper.warm ? const Color(0xFF25201B) : Colors.white;
  Timer? _directionTimer;
  bool _showDirection = false;
  final _zoomRequest = ValueNotifier<_ZoomRequest?>(null);
  final _chapterCache = <int, List<MangaPageImage>>{};
  CancelToken? _prefetchToken;
  int? _prefetchIndex;
  Future<void>? _prefetch;
  late int _chapterIndex = _args.chapterIndex;
  late final ValueNotifier<int> _pageNotifier = ValueNotifier<int>(
    _args.initialPage,
  );
  int get _currentPage => _pageNotifier.value;
  set _currentPage(int v) => _pageNotifier.value = v;

  bool _hudVisible = true;
  bool _loading = false;
  bool _chapterEndPrompt = false;
  bool _spreadZoomed = false;
  bool _webtoonZoomed = false;
  String? _error;
  List<MangaPageImage> _pages = const <MangaPageImage>[];
  CancelToken? _token;
  final Map<int, int> _retrySeeds = <int, int>{};
  final Map<String, double> _pageAspectRatios = <String, double>{};
  final Set<String> _precachedKeys = <String>{};
  final GlobalKey _webtoonViewportKey = GlobalKey();
  final Map<int, GlobalKey> _webtoonItemKeys = <int, GlobalKey>{};
  final ImageDownloadLimiter _imageLimiter = ImageDownloadLimiter(
    maxConcurrent: 4,
  );
  bool _programmaticWebtoonScroll = false;
  bool _webtoonSyncScheduled = false;
  DateTime _lastWheelAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _preferredRtl = true;

  PageController? _pageController;
  final ScrollController _webtoonController = ScrollController();
  final TransformationController _webtoonTransform = TransformationController();
  Offset _lastWebtoonDoubleTap = Offset.zero;

  static const int _demoPageCount = 6;
  static const _MangaScrollBehavior _scrollBehavior = _MangaScrollBehavior();

  bool get _isDemo => _args.demo || _args.detail == null || _args.rule == null;
  int get _groupIndex => _args.groupIndex;
  List<MangaChapter> get _chapters =>
      _args.detail!.chaptersForGroup(_groupIndex);
  int get _totalPages => _isDemo ? _demoPageCount : _pages.length;

  String get _bookTitle => _isDemo ? '月下分镜 · 阅读器交互演示' : _args.detail!.title;

  String get _chapterTitle {
    if (_isDemo) return '第 1 话 · 离线矢量样页';
    final List<MangaChapter> chapters = _chapters;
    if (_chapterIndex < 0 || _chapterIndex >= chapters.length) return '';
    return chapters[_chapterIndex].title;
  }

  String? get _nextChapterTitle {
    if (_isDemo) return null;
    final List<MangaChapter> chapters = _chapters;
    if (_chapterIndex + 1 >= chapters.length) return null;
    return chapters[_chapterIndex + 1].title;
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
    _webtoonTransform.addListener(_onWebtoonTransformChanged);
    if (!_isDemo) {
      _loadChapter(_chapterIndex, initialPage: _args.initialPage);
    }
  }

  void _syncSystemUi(bool showHud) {
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        showHud ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      ).catchError((Object _) {}),
    );
  }

  void _toggleHud([bool? next]) {
    final bool target = next ?? !_hudVisible;
    if (_hudVisible == target && !_chapterEndPrompt) return;
    setState(() {
      _hudVisible = target;
      if (target) _chapterEndPrompt = false;
    });
    _syncSystemUi(target);
  }

  void _onWebtoonTransformChanged() {
    final bool zoomed = _webtoonTransform.value.getMaxScaleOnAxis() > 1.04;
    if (zoomed != _webtoonZoomed && mounted) {
      setState(() => _webtoonZoomed = zoomed);
    }
  }

  void _toggleWebtoonDoubleTapZoom() {
    if (_webtoonTransform.value.getMaxScaleOnAxis() > 1.05) {
      _webtoonTransform.value = Matrix4.identity();
      return;
    }
    const double scale = 2.0;
    final Offset tap = _lastWebtoonDoubleTap;
    _webtoonTransform.value = Matrix4.identity()
      ..translateByDouble(-tap.dx * (scale - 1), -tap.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  void dispose() {
    _syncSystemUi(true);
    _token?.cancel();
    _prefetchToken?.cancel();
    _directionTimer?.cancel();
    _zoomRequest.dispose();
    _pageController?.dispose();
    _webtoonController.removeListener(_onWebtoonScroll);
    _webtoonController.dispose();
    _webtoonTransform.removeListener(_onWebtoonTransformChanged);
    _webtoonTransform.dispose();
    _pageNotifier.dispose();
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

  String _pageRangeLabel(MangaReadingMode mode, int page) {
    if (_totalPages <= 0) return '0 / 0';
    if (!mode.isDouble) return '${page + 1} / $_totalPages';
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    if (spreads.isEmpty) return '${page + 1} / $_totalPages';
    final List<int> pair = spreads[_spreadIndexForPage(spreads, page)];
    if (pair.length == 2) {
      return '${pair.first + 1}-${pair.last + 1} / $_totalPages';
    }
    return '${pair.first + 1} / $_totalPages';
  }

  Future<List<MangaPageImage>> _fetchPages(
    int index,
    CancelToken token, {
    bool bypassCache = false,
  }) {
    final rule = _args.rule!;
    final detail = _args.detail!;
    final MangaChapter chapter = _chapters[index];
    return MangaClient(
      dio: rule.useProxy
          ? ref.read(metadataDioProvider)
          : ref.read(macCmsClientProvider).transport,
      sourceKey: detail.sourceKey,
      hostHealth: ref.read(mangaHostHealthProvider),
      cache: ref.read(mangaResponseCacheProvider),
    ).fetchChapterPages(
      rule,
      chapter.url,
      fallbackUrls: chapter.fallbackUrls,
      bypassCache: bypassCache,
      cancelToken: token,
    );
  }

  void _putChapterCache(int index, List<MangaPageImage> pages) {
    _chapterCache[index] = pages;
    // 仅保留当前话及相邻前/后话，避免长篇阅读会话内存无限增长。
    _chapterCache.removeWhere(
      (int k, _) => (k - _chapterIndex).abs() > 1 && k != index,
    );
  }

  Future<void> _prefetchNext(int index) async {
    final token = _prefetchToken = CancelToken();
    _prefetchIndex = index;
    try {
      final pages = await _fetchPages(index, token);
      if (mounted && !token.isCancelled) _putChapterCache(index, pages);
    } catch (_) {
      // 预取失败不打断当前阅读，进入该话时由前台重新请求并明确报错。
    } finally {
      if (_prefetchToken == token) {
        _prefetchToken = null;
        _prefetchIndex = null;
        _prefetch = null;
      }
    }
  }

  static const double _webtoonMaxWidth = 880.0;
  static const double _webtoonVerticalPadding = 72.0;

  double _fallbackWebtoonAspectRatio() {
    if (_pageAspectRatios.isEmpty) return 1 / 1.35;
    final List<double> sorted = _pageAspectRatios.values
        .where((double r) => r.isFinite && r > 0)
        .toList()
      ..sort();
    if (sorted.isEmpty) return 1 / 1.35;
    return sorted[sorted.length ~/ 2].clamp(0.22, 2.0);
  }

  double _estimatedWebtoonPageHeight(int index, double width, double dpr) {
    final String ratioKey = index < _pages.length
        ? '$_chapterIndex:$index:${_pages[index].url}'
        : '';
    final double? known = ratioKey.isEmpty ? null : _pageAspectRatios[ratioKey];
    if (known != null && known > 0) {
      return ((width / known) * dpr).round() / dpr;
    }
    final double fallbackRatio = _fallbackWebtoonAspectRatio();
    final double est = (width / fallbackRatio).clamp(320.0, 1400.0);
    return (est * dpr).round() / dpr;
  }

  ImageProvider _buildPageImageProvider(
    int index, {
    required bool webtoon,
    double? webtoonWidth,
    double? dpr,
    bool watchProviders = false,
  }) {
    final MangaPageImage page = _pages[index];
    final int seed = _retrySeeds[index] ?? 0;
    final PlayerAndNetworkPrefs prefs = watchProviders
        ? ref.watch(playerPrefsProvider)
        : ref.read(playerPrefsProvider);
    final Dio dio = page.useProxy
        ? (watchProviders
              ? ref.watch(metadataDioProvider)
              : ref.read(metadataDioProvider))
        : (watchProviders
              ? ref.watch(macCmsClientProvider).transport
              : ref.read(macCmsClientProvider).transport);
    final String proxyTag = page.useProxy && prefs.proxySplitEnabled
        ? 'manga-proxy-${prefs.metadataProxyUrl}-$seed'
        : 'manga-$seed';
    final DioNetworkImage base = DioNetworkImage(
      page.url,
      dio: dio,
      proxyKey: proxyTag,
      headers: page.headers,
      maxBytes: DioNetworkImage.mangaPageMaxBytes,
      maxRetries: 2,
      receiveTimeout: const Duration(seconds: 25),
      allowCrossHostHttpsRedirect: true,
      limiter: _imageLimiter,
    );
    if (!webtoon ||
        webtoonWidth == null ||
        dpr == null ||
        webtoonWidth <= 0 ||
        dpr <= 0) {
      return base;
    }
    final int cacheWidth = (webtoonWidth * dpr).round().clamp(720, 2200);
    return ResizeImage.resizeIfNeeded(cacheWidth, null, base);
  }

  void _precacheAhead() {
    if (_isDemo || !mounted || _pages.isEmpty) return;
    final MangaReadingMode mode = ref.read(playerPrefsProvider).mangaReadingMode;
    final next = _chapterIndex + 1;
    if (_pages.length - _currentPage <= 3 &&
        next < _chapters.length &&
        !_chapterCache.containsKey(next) &&
        _prefetchToken == null) {
      _prefetch = _prefetchNext(next);
    }
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double webtoonWidth = math.min(screenWidth, _webtoonMaxWidth);
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    // 条漫本身已有大视口缓存，仅顺延预取前方 2 页且与可见页共用 4 路并发队列与同一 ResizeImage 键。
    final int aheadCount = mode.isWebtoon ? 2 : 3;
    final int end = math.min(_pages.length - 1, _currentPage + aheadCount);
    for (int i = _currentPage + 1; i <= end; i++) {
      final MangaPageImage page = _pages[i];
      final int seed = _retrySeeds[i] ?? 0;
      final String cacheId =
          '$_chapterIndex:$i:${page.url}:$seed:${mode.isWebtoon ? webtoonWidth.round() : 0}';
      if (!_precachedKeys.add(cacheId)) continue;
      final ImageProvider provider = _buildPageImageProvider(
        i,
        webtoon: mode.isWebtoon,
        webtoonWidth: webtoonWidth,
        dpr: dpr,
      );
      unawaited(
        precacheImage(
          provider,
          context,
          onError: (_, _) {
            _precachedKeys.remove(cacheId);
            unawaited(provider.evict().catchError((Object _) => false));
          },
        ),
      );
    }
  }

  Future<void> _loadChapter(
    int chapterIndex, {
    int initialPage = 0,
    bool forceRefresh = false,
  }) async {
    if (_isDemo) return;
    if (chapterIndex < 0 || chapterIndex >= _chapters.length) return;
    _token?.cancel();
    final CancelToken request = CancelToken();
    _token = request;
    if (forceRefresh) {
      _chapterCache.remove(chapterIndex);
    }
    _currentPage = initialPage;
    setState(() {
      _chapterIndex = chapterIndex;
      _loading = true;
      _chapterEndPrompt = false;
      _spreadZoomed = false;
      _error = null;
      _pages = const <MangaPageImage>[];
      _retrySeeds.clear();
      _pageAspectRatios.clear();
      _precachedKeys.clear();
      _webtoonItemKeys.clear();
    });
    _webtoonTransform.value = Matrix4.identity();
    if (_webtoonZoomed) {
      _webtoonZoomed = false;
    }
    try {
      if (!forceRefresh && _prefetchIndex == chapterIndex) {
        await _prefetch;
        if (request.isCancelled || !mounted) return;
      } else {
        _prefetchToken?.cancel();
        _prefetchToken = null;
        _prefetchIndex = null;
        _prefetch = null;
      }
      final loaded =
          (!forceRefresh ? _chapterCache[chapterIndex] : null) ??
          await _fetchPages(
            chapterIndex,
            request,
            bypassCache: forceRefresh,
          );
      if (request.isCancelled || !mounted) return;
      _putChapterCache(chapterIndex, loaded);
      final int clampedPage = initialPage.clamp(
        0,
        math.max(0, loaded.length - 1),
      );
      _currentPage = clampedPage;
      setState(() {
        _pages = loaded;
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
    final MangaReadingMode mode = ref
        .read(playerPrefsProvider)
        .mangaReadingMode;
    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    final int spreadIdx = _spreadIndexForPage(spreads, page);
    _pageController?.dispose();
    _pageController = PageController(initialPage: spreadIdx);
    _webtoonTransform.value = Matrix4.identity();
    if (!mode.isWebtoon) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_webtoonController.hasClients) return;
      if (page <= 0) {
        _webtoonController.jumpTo(0);
      } else {
        final double target = _resolveWebtoonTargetOffset(page);
        _webtoonController.jumpTo(target);
      }
    });
  }

  double _resolveWebtoonTargetOffset(int targetPage) {
    final ScrollPosition pos = _webtoonController.position;
    final RenderBox? viewportBox =
        _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? itemBox =
        _webtoonItemKeys[targetPage]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (viewportBox != null &&
        viewportBox.hasSize &&
        itemBox != null &&
        itemBox.hasSize) {
      final double itemTop = itemBox
          .localToGlobal(Offset.zero, ancestor: viewportBox)
          .dy;
      return (pos.pixels + itemTop - _webtoonVerticalPadding).clamp(
        0.0,
        pos.maxScrollExtent,
      );
    }
    final double width = math.min(
      MediaQuery.sizeOf(context).width,
      _webtoonMaxWidth,
    );
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    double sum = _webtoonVerticalPadding;
    for (int i = 0; i < targetPage; i++) {
      sum += _estimatedWebtoonPageHeight(i, width, dpr);
    }
    return sum.clamp(0.0, pos.maxScrollExtent);
  }

  void _scheduleWebtoonSync() {
    if (_webtoonSyncScheduled || !mounted) return;
    _webtoonSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _webtoonSyncScheduled = false;
      if (mounted && !_programmaticWebtoonScroll) {
        _syncWebtoonVisiblePage();
      }
    });
  }

  void _syncWebtoonVisiblePage() {
    if (!_webtoonController.hasClients || _totalPages <= 1) return;
    final RenderBox? viewportBox =
        _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.hasSize) return;
    final double viewportHeight = viewportBox.size.height;
    if (viewportHeight <= 0) return;

    final Map<int, ({double top, double bottom})> extents =
        <int, ({double top, double bottom})>{};
    for (final MapEntry<int, GlobalKey> entry in _webtoonItemKeys.entries) {
      final RenderObject? ro = entry.value.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final double top = ro
          .localToGlobal(Offset.zero, ancestor: viewportBox)
          .dy;
      extents[entry.key] = (top: top, bottom: top + ro.size.height);
    }
    if (extents.isEmpty) return;

    final ScrollPosition pos = _webtoonController.position;
    final bool atTop = pos.pixels <= pos.minScrollExtent + 4.0;
    final bool atBottom =
        pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 4.0;
    final int? visible = resolveWebtoonVisiblePage(
      viewportHeight: viewportHeight,
      itemExtents: extents,
      atTop: atTop,
      atBottom: atBottom,
    );
    if (visible != null && visible != _currentPage) {
      _currentPage = visible;
      _persistProgress();
      _precacheAhead();
    }
  }

  void _onWebtoonScroll() {
    if (_programmaticWebtoonScroll) return;
    // ScrollController 监听在 RenderViewport.performLayout 之前触发，必须延迟到本帧布局完成后读取真实几何。
    _scheduleWebtoonSync();
  }

  void _onWebtoonPageMetricsResolved(
    int pageIndex,
    String ratioKey,
    double ratio,
    double heightDelta,
  ) {
    _pageAspectRatios[ratioKey] = ratio;
    // 若视口严格上方的已滚过页在晚到解码后改变高度，补偿滚动像素以冻结当前阅读画面与页码。
    if (pageIndex < _currentPage &&
        heightDelta.abs() >= 1.0 &&
        _webtoonController.hasClients &&
        !_webtoonController.position.isScrollingNotifier.value) {
      final RenderBox? viewportBox =
          _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
      final RenderBox? itemBox =
          _webtoonItemKeys[pageIndex]?.currentContext?.findRenderObject()
              as RenderBox?;
      if (viewportBox != null &&
          viewportBox.hasSize &&
          itemBox != null &&
          itemBox.hasSize) {
        final double itemBottom =
            itemBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy +
            itemBox.size.height;
        if (itemBottom <= 16.0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !_webtoonController.hasClients ||
                _webtoonController.position.isScrollingNotifier.value) {
              return;
            }
            final ScrollPosition pos = _webtoonController.position;
            final double compensated = (pos.pixels + heightDelta).clamp(
              0.0,
              pos.maxScrollExtent,
            );
            if ((compensated - pos.pixels).abs() >= 0.5) {
              pos.correctPixels(compensated);
            }
          });
        }
      }
    }
    _scheduleWebtoonSync();
  }

  void _persistProgress() {
    if (_isDemo || _totalPages <= 0) return;
    final MangaDetail detail = _args.detail!;
    final List<MangaChapter> chapters = _chapters;
    if (_chapterIndex < 0 || _chapterIndex >= chapters.length) return;
    final MangaChapter chapter = chapters[_chapterIndex];
    ref
        .read(watchHistoryProvider.notifier)
        .saveIfMounted(
          WatchProgressData(
            itemKey: detail.itemKey,
            sourceKey: detail.sourceKey,
            vodId: detail.mangaId,
            title: detail.title,
            coverUrl: detail.coverUrl,
            lineIndex: _groupIndex,
            episodeOrdinal: chapter.ordinal,
            episodeLabel: chapter.title,
            positionMs: _currentPage + 1,
            durationMs: _totalPages,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
          domain: MediaDomain.manga,
        );
  }

  void _jumpToPage(int page, MangaReadingMode mode) {
    if (_totalPages <= 0) return;
    final int clamped = page.clamp(0, _totalPages - 1);
    if (_chapterEndPrompt) {
      setState(() => _chapterEndPrompt = false);
    }
    _currentPage = clamped;
    _persistProgress();
    _precacheAhead();
    if (mode.isWebtoon) {
      if (_webtoonController.hasClients && _totalPages > 1) {
        final double targetOffset = _resolveWebtoonTargetOffset(clamped);
        _programmaticWebtoonScroll = true;
        unawaited(
          _webtoonController
              .animateTo(
                targetOffset,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              )
              .catchError((Object _) {})
              .whenComplete(() {
                _programmaticWebtoonScroll = false;
                if (mounted) _scheduleWebtoonSync();
              }),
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
      if (_chapterEndPrompt) {
        setState(() => _chapterEndPrompt = false);
      }
      _jumpToPage(spreads[nextSpread].first, mode);
    } else if (delta > 0 &&
        !_isDemo &&
        _chapterIndex + 1 < _chapters.length) {
      // 首次到达末页时展示轻量章末过渡卡防误滑硬切，再次翻页直接进入下一话。
      if (_chapterEndPrompt) {
        _loadChapter(_chapterIndex + 1);
      } else {
        setState(() => _chapterEndPrompt = true);
      }
    } else if (delta < 0 && !_isDemo && _chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1);
    }
  }

  void _flashDirection() {
    _directionTimer?.cancel();
    setState(() => _showDirection = true);
    _directionTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _showDirection = false);
    });
  }

  void _setMode(MangaReadingMode next) {
    if (!next.isWebtoon &&
        next.isRtl != _preferredRtl &&
        ModalRoute.isCurrentOf(context) != false) {
      _flashDirection();
    }
    if (!next.isWebtoon) {
      _preferredRtl = next.isRtl;
    }
    ref.read(playerPrefsProvider.notifier).setMangaReadingMode(next);
    _resetControllersToPage(_currentPage);
    setState(() {
      _chapterEndPrompt = false;
      _spreadZoomed = false;
    });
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
        !_isDemo && _chapterIndex + 1 < _chapters.length;
    final bool narrow = MediaQuery.sizeOf(context).width < 420;
    final Duration hudDuration = GemiNekoMotion.resolve(
      context,
      GemiNekoMotion.fast,
    );

    final Widget prevChapterBtn = IconButton(
      tooltip: '上一话',
      onPressed: hasPrevChapter ? () => _loadChapter(_chapterIndex - 1) : null,
      icon: Icon(
        mode.isRtl ? FLucideIcons.skipForward : FLucideIcons.skipBack,
        size: 18,
        color: hasPrevChapter ? Colors.white : Colors.white38,
      ),
    );
    final Widget nextChapterBtn = IconButton(
      tooltip: '下一话',
      onPressed: hasNextChapter ? () => _loadChapter(_chapterIndex + 1) : null,
      icon: Icon(
        mode.isRtl ? FLucideIcons.skipBack : FLucideIcons.skipForward,
        size: 18,
        color: hasNextChapter ? Colors.white : Colors.white38,
      ),
    );

    void zoom(double step) {
      if (_totalPages == 0) return;
      if (mode.isWebtoon) {
        _zoomAtCenter(_webtoonTransform, MediaQuery.sizeOf(context), step);
      } else {
        final index = _spreadIndexForPage(
          buildMangaSpreads(_totalPages, mode),
          _currentPage,
        );
        _zoomRequest.value = (index: index, step: step);
        _zoomRequest.value = null;
      }
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (final meta in [true, false]) ...{
          for (final key in [
            LogicalKeyboardKey.equal,
            LogicalKeyboardKey.add,
            LogicalKeyboardKey.numpadAdd,
          ])
            for (final shift in [false, true])
              SingleActivator(
                key,
                meta: meta,
                control: !meta,
                shift: shift,
              ): () =>
                  zoom(.25),
          for (final key in [
            LogicalKeyboardKey.minus,
            LogicalKeyboardKey.numpadSubtract,
          ])
            SingleActivator(key, meta: meta, control: !meta): () => zoom(-.25),
          for (final key in [
            LogicalKeyboardKey.digit0,
            LogicalKeyboardKey.numpad0,
          ])
            SingleActivator(key, meta: meta, control: !meta): () => zoom(0),
        },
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
          backgroundColor: _paper.color,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_loading)
                Center(child: CircularProgressIndicator(color: _ink))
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
                          style: TextStyle(color: _ink),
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

              // HUD 隐藏时在屏幕底角保留高对比度微状态角标（长章节名省略并优先保全页码）
              if (!_hudVisible &&
                  !_loading &&
                  _error == null &&
                  _totalPages > 0)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: IgnorePointer(
                    child: SafeArea(
                      top: false,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: ValueListenableBuilder<int>(
                            valueListenable: _pageNotifier,
                            builder: (_, int page, _) => DecoratedBox(
                              key: const Key('manga-corner-status'),
                              decoration: BoxDecoration(
                                color: context.gemiColors.isOled
                                    ? const Color(0xFF000000)
                                    : const Color(0xDB0B0D12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  width: 0.6,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '$_chapterTitle · ${_pageRangeLabel(mode, page)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 翻页模式章末轻量过渡卡（叠深色内衬保障暖纸底及降级玻璃均 ≥ 4.5:1 对比度）
              if (_chapterEndPrompt && hasNextChapter)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: _hudVisible ? 94 : 26,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: GlassPanel(
                        key: const Key('manga-chapter-end-card'),
                        forceDark: true,
                        radius: 16,
                        rimStrength: 0.80,
                        child: ColoredBox(
                          color: context.gemiColors.isOled
                              ? const Color(0xFF000000)
                              : const Color(0xCC0B0D12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '本话已读完 · $_chapterTitle',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xE6FFFFFF),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '下一话：${_nextChapterTitle ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xE6FFFFFF,
                                        ),
                                      ),
                                      onPressed: () => setState(
                                        () => _chapterEndPrompt = false,
                                      ),
                                      child: const Text('留在当前页'),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(
                                          0xFF09090B,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _loadChapter(_chapterIndex + 1),
                                      child: const Text('进入下一话'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, .48),
                  child: AnimatedSwitcher(
                    duration: hudDuration,
                    child: _showDirection && !mode.isWebtoon
                        ? GlassPanel(
                            key: ValueKey(mode.isRtl),
                            forceDark: true,
                            child: ColoredBox(
                              color: const Color(0xCC0B0D12),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Text(
                                  mode.isRtl
                                      ? '← 下一页 · 轻点菜单 · 上一页 →'
                                      : '← 上一页 · 轻点菜单 · 下一页 →',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
              if (hasMacOsTrafficLights(ref))
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: kMacOsOverlayHudTopInset,
                  child: MacOsWindowDragRegion(child: SizedBox.expand()),
                ),
              // 顶部液态玻璃 HUD（平滑淡入滑出）
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AnimatedSwitcher(
                  duration: hudDuration,
                  switchInCurve: GemiNekoMotion.smoothOut,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, -0.24),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                  child: _hudVisible
                      ? SafeArea(
                          key: const ValueKey<String>('manga-top-hud'),
                          bottom: false,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              12,
                              10 +
                                  (hasMacOsTrafficLights(ref)
                                      ? kMacOsOverlayHudTopInset
                                      : 0),
                              12,
                              0,
                            ),
                            child: GlassPanel(
                              forceDark: true,
                              radius: 16,
                              rimStrength: 0.82,
                              child: Row(
                                children: [
                                  IconButton(
                                    visualDensity: narrow
                                        ? VisualDensity.compact
                                        : VisualDensity.standard,
                                    tooltip: '返回',
                                    icon: const Icon(
                                      FLucideIcons.arrowLeft,
                                      size: 19,
                                      color: Colors.white,
                                    ),
                                    onPressed: () => context.canPop()
                                        ? context.pop()
                                        : context.go('/discover'),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _bookTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: narrow ? 13 : 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '$_chapterTitle · ${mode.label}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xEBFFFFFF),
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!mode.isWebtoon)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        minimumSize: Size(0, narrow ? 36 : 40),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: narrow ? 6 : 10,
                                        ),
                                        textStyle: TextStyle(
                                          fontSize: narrow ? 12 : 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _setMode(mode.withRtl(!mode.isRtl)),
                                      child: Text(
                                        mode.isRtl ? '日漫 右→左' : '左→右',
                                      ),
                                    ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      minimumSize: Size(0, narrow ? 36 : 40),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: narrow ? 6 : 10,
                                      ),
                                      textStyle: TextStyle(
                                        fontSize: narrow ? 12 : 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    onPressed: () => _showModeSheet(context),
                                    child: const Text('模式'),
                                  ),
                                  if (!_isDemo)
                                    IconButton(
                                      visualDensity: narrow
                                          ? VisualDensity.compact
                                          : VisualDensity.standard,
                                      tooltip: '章节目录',
                                      icon: const Icon(
                                        FLucideIcons.list,
                                        size: 18,
                                        color: Colors.white,
                                      ),
                                      onPressed: () =>
                                          _showChaptersSheet(context),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey<String>('manga-top-empty'),
                        ),
                ),
              ),

              // 底部液态玻璃进度与翻话栏（ValueListenableBuilder 局部刷新，零整页重建）
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedSwitcher(
                  duration: hudDuration,
                  switchInCurve: GemiNekoMotion.smoothOut,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.24),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                  child: (_hudVisible && _totalPages > 0)
                      ? SafeArea(
                          key: const ValueKey<String>('manga-bottom-hud'),
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: GlassPanel(
                              forceDark: true,
                              radius: 16,
                              rimStrength: 0.82,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _pageNotifier,
                                  builder: (_, int page, _) => Row(
                                    children: [
                                      mode.isRtl
                                          ? nextChapterBtn
                                          : prevChapterBtn,
                                      Expanded(
                                        child: Directionality(
                                          textDirection: mode.isRtl
                                              ? TextDirection.rtl
                                              : TextDirection.ltr,
                                          child: Slider(
                                            value: page
                                                .clamp(
                                                  0,
                                                  math.max(0, _totalPages - 1),
                                                )
                                                .toDouble(),
                                            min: 0,
                                            max: math
                                                .max(1, _totalPages - 1)
                                                .toDouble(),
                                            divisions: _totalPages > 1
                                                ? _totalPages - 1
                                                : 1,
                                            activeColor: Colors.white,
                                            onChanged: _totalPages > 1
                                                ? (double v) => _jumpToPage(
                                                    v.round(),
                                                    mode,
                                                  )
                                                : null,
                                          ),
                                        ),
                                      ),
                                      if (MediaQuery.sizeOf(context).width >=
                                              840 &&
                                          (_webtoonZoomed || _spreadZoomed))
                                        TextButton(
                                          onPressed: () => zoom(0),
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.white,
                                          ),
                                          child: const Text('缩放归位'),
                                        ),
                                      Text(
                                        _pageRangeLabel(mode, page),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      mode.isRtl
                                          ? prevChapterBtn
                                          : nextChapterBtn,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey<String>('manga-bottom-empty'),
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
      final bool hasFooter = !_isDemo;
      final double viewportHeight = MediaQuery.sizeOf(context).height;
      return GestureDetector(
        key: const Key('manga-reader-stage'),
        behavior: HitTestBehavior.translucent,
        onTap: _toggleHud,
        onDoubleTapDown: (TapDownDetails d) =>
            _lastWebtoonDoubleTap = d.localPosition,
        onDoubleTap: _toggleWebtoonDoubleTapZoom,
        child: _PinchOnlyZoomViewer(
          transformationController: _webtoonTransform,
          minScale: 1.0,
          maxScale: 3.0,
          panEnabled: _webtoonZoomed,
          child: ScrollConfiguration(
            behavior: _scrollBehavior,
            child: KeyedSubtree(
              key: _webtoonViewportKey,
              child: ListView.builder(
                key: ValueKey<String>(
                  'manga-webtoon-$_chapterIndex-$_totalPages',
                ),
                controller: _webtoonController,
                physics: _webtoonZoomed
                    ? const NeverScrollableScrollPhysics()
                    : null,
                scrollCacheExtent: ScrollCacheExtent.pixels(
                  math.max(1600.0, viewportHeight * 2.5),
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: _webtoonVerticalPadding,
                ),
                itemCount: _totalPages + (hasFooter ? 1 : 0),
                itemBuilder: (context, index) {
                  if (hasFooter && index == _totalPages) {
                    return _buildWebtoonEndCard();
                  }
                  final GlobalKey itemKey = _webtoonItemKeys.putIfAbsent(
                    index,
                    GlobalKey.new,
                  );
                  return RepaintBoundary(
                    child: KeyedSubtree(
                      key: itemKey,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: _webtoonMaxWidth,
                          ),
                          child: _buildPageTile(index, fitWidth: true),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    final List<List<int>> spreads = buildMangaSpreads(_totalPages, mode);
    return Listener(
      onPointerSignal: (PointerSignalEvent event) {
        if (event is! PointerScrollEvent || _spreadZoomed) return;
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
            if (_spreadZoomed) {
              _toggleHud();
              return;
            }
            final double x = details.localPosition.dx;
            if (x < box.maxWidth * 0.30) {
              _stepPage(mode.isRtl ? 1 : -1, mode);
            } else if (x > box.maxWidth * 0.70) {
              _stepPage(mode.isRtl ? -1 : 1, mode);
            } else {
              _toggleHud();
            }
          },
          child: ScrollConfiguration(
            behavior: _scrollBehavior,
            child: PageView.builder(
              key: ValueKey<String>(
                'manga-pager-${mode.name}-$_chapterIndex-$_totalPages',
              ),
              controller: _pageController,
              physics: _spreadZoomed
                  ? const NeverScrollableScrollPhysics()
                  : null,
              reverse: mode.isRtl,
              itemCount: spreads.length,
              onPageChanged: (int spreadIdx) {
                final int leadPage = spreads[spreadIdx].first;
                if (_chapterEndPrompt || _spreadZoomed) {
                  setState(() {
                    _chapterEndPrompt = false;
                    _spreadZoomed = false;
                  });
                }
                if (leadPage != _currentPage) {
                  _currentPage = leadPage;
                  _persistProgress();
                  _precacheAhead();
                }
              },
              itemBuilder: (context, spreadIdx) {
                final List<int> ordered = orderSpreadForDisplay(
                  spreads[spreadIdx],
                  mode,
                );
                return _ZoomableSpread(
                  index: spreadIdx,
                  zoomRequest: _zoomRequest,
                  key: ValueKey<String>(
                    'spread-${mode.name}-$_chapterIndex-$spreadIdx',
                  ),
                  onZoomChanged: (bool zoomed) {
                    if (zoomed != _spreadZoomed && mounted) {
                      setState(() => _spreadZoomed = zoomed);
                    }
                  },
                  child: Center(
                    child: ordered.length == 2
                        ? Stack(
                            alignment: Alignment.center,
                            children: [
                              Row(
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
                              ),
                              Positioned(
                                top: _isDemo ? 16 : 0,
                                bottom: _isDemo ? 16 : 0,
                                width: context.gemiColors.isOled ? 1.5 : 22,
                                child: IgnorePointer(
                                  key: const Key('manga-book-spine'),
                                  child: context.gemiColors.isOled
                                      ? const ColoredBox(
                                          color: Color(0xFF000000),
                                        )
                                      : const DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                Colors.transparent,
                                                Color(0x18000000),
                                                Color(0x5C000000),
                                                Color(0x18000000),
                                                Colors.transparent,
                                              ],
                                              stops: [0, .32, .5, .68, 1],
                                            ),
                                          ),
                                        ),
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

  Widget _buildWebtoonEndCard() {
    final String? nextTitle = _nextChapterTitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: GlassPanel(
            key: const Key('manga-chapter-end-card'),
            forceDark: true,
            radius: 16,
            rimStrength: 0.80,
            child: ColoredBox(
              color: context.gemiColors.isOled
                  ? const Color(0xFF000000)
                  : const Color(0xCC0B0D12),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '本话已读完 · $_chapterTitle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xE6FFFFFF),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      nextTitle != null ? '下一话：$nextTitle' : '已是最后一话',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    if (nextTitle != null) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF09090B),
                        ),
                        onPressed: () => _loadChapter(_chapterIndex + 1),
                        icon: const Icon(FLucideIcons.chevronRight, size: 16),
                        label: const Text('进入下一话'),
                      ),
                    ],
                  ],
                ),
              ),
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
        heightFactor: 1,
        alignment: alignment,
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: fitWidth ? 4 : 16,
            horizontal: fitWidth
                ? 8
                : alignment == Alignment.center
                ? 2
                : 0,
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
    final double webtoonWidth = math.min(
      MediaQuery.sizeOf(context).width,
      _webtoonMaxWidth,
    );
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final String ratioKey = '$_chapterIndex:$index:${page.url}';
    final ImageProvider provider = _buildPageImageProvider(
      index,
      webtoon: fitWidth,
      webtoonWidth: fitWidth ? webtoonWidth : null,
      dpr: fitWidth ? dpr : null,
      watchProviders: true,
    );
    if (fitWidth) {
      return _WebtoonPageImage(
        key: ValueKey<String>('manga-page-${page.url}-$seed'),
        provider: provider,
        pageIndex: index,
        ink: _ink,
        cachedAspectRatio: _pageAspectRatios[ratioKey],
        fallbackAspectRatio: _fallbackWebtoonAspectRatio(),
        onMetricsResolved: (double ratio, double heightDelta) =>
            _onWebtoonPageMetricsResolved(index, ratioKey, ratio, heightDelta),
        onRetryPage: () => setState(() => _retrySeeds[index] = seed + 1),
        onRefreshChapter: _isDemo
            ? null
            : () => _loadChapter(
                _chapterIndex,
                initialPage: index,
                forceRefresh: true,
              ),
      );
    }
    return Image(
      key: ValueKey<String>('manga-page-${page.url}-$seed'),
      image: provider,
      alignment: alignment,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (
        BuildContext context,
        Widget child,
        int? frame,
        bool wasSynchronouslyLoaded,
      ) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return SizedBox(
          height: 320,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  FLucideIcons.image,
                  size: 24,
                  color: _ink.withValues(alpha: 0.42),
                ),
                const SizedBox(height: 8),
                Text(
                  '第 ${index + 1} 页加载中',
                  style: TextStyle(color: _ink.withValues(alpha: 0.72)),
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
              Text('第 ${index + 1} 页图片加载失败', style: TextStyle(color: _ink)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: _ink),
                    onPressed: () =>
                        setState(() => _retrySeeds[index] = seed + 1),
                    child: const Text('重试本页'),
                  ),
                  if (!_isDemo)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: _ink),
                      onPressed: () => _loadChapter(
                        _chapterIndex,
                        initialPage: index,
                        forceRefresh: true,
                      ),
                      child: const Text('刷新本话'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showModeSheet(BuildContext context) async {
    final wasRtl = _preferredRtl;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 540),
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
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      GemiFilterPill(
                        label: '右到左（日漫）',
                        selected: !active.isWebtoon && active.isRtl,
                        onTap: () => pick(
                          active.isWebtoon
                              ? MangaReadingMode.singleRtl
                              : active.withRtl(true),
                        ),
                      ),
                      GemiFilterPill(
                        label: '左到右（国漫/美漫）',
                        selected: !active.isWebtoon && !active.isRtl,
                        onTap: () => pick(
                          active.isWebtoon
                              ? MangaReadingMode.single
                              : active.withRtl(false),
                        ),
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
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      GemiFilterPill(
                        label: '单页翻页',
                        selected: active.isSingle,
                        onTap: () => pick(
                          rtl
                              ? MangaReadingMode.singleRtl
                              : MangaReadingMode.single,
                        ),
                      ),
                      GemiFilterPill(
                        label: '双页对开',
                        selected: active.isDouble && !active.hasSingleCover,
                        onTap: () => pick(
                          rtl
                              ? MangaReadingMode.doubleRtl
                              : MangaReadingMode.doubleLtr,
                        ),
                      ),
                      GemiFilterPill(
                        label: '双页 · 首页单排',
                        selected: active.hasSingleCover,
                        onTap: () => pick(
                          rtl
                              ? MangaReadingMode.doubleCoverRtl
                              : MangaReadingMode.doubleCoverLtr,
                        ),
                      ),
                      GemiFilterPill(
                        label: '条漫长滑',
                        selected: active.isWebtoon,
                        onTap: () => pick(MangaReadingMode.webtoon),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '阅读底色',
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final paper in _Paper.values)
                        Builder(
                          builder: (BuildContext pillCtx) {
                            final GemiNekoSemanticColors pillGemi =
                                pillCtx.gemiColors;
                            final bool selectedPaper = paper == _paper;
                            final Color pillBg = selectedPaper
                                ? pillGemi.controlAccent
                                : pillGemi.elevatedSurface;
                            final bool needsContrastRing =
                                GemiNekoTheme.contrastRatio(
                                  paper.color,
                                  pillBg,
                                ) <
                                3.0;
                            final Color swatchBorder = needsContrastRing
                                ? GemiNekoTheme.contrastForeground(pillBg)
                                : pillGemi.glassBorder;
                            return GemiFilterPill(
                              label: paper.label,
                              selected: selectedPaper,
                              leading: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: paper.color,
                                    border: Border.all(
                                      color: swatchBorder,
                                      width: needsContrastRing ? 1.1 : 0.8,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: selectedPaper
                                      ? Icon(
                                          FLucideIcons.check,
                                          size: 10,
                                          color:
                                              GemiNekoTheme.contrastForeground(
                                                paper.color,
                                              ),
                                        )
                                      : null,
                                ),
                              ),
                              onTap: () {
                                setState(() => _paper = paper);
                                setSheetState(() {});
                              },
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    active.isWebtoon
                        ? '条漫模式：上下连续滑动，轻点中央显隐工具栏，双击可 2.0x 放大查看细节。'
                        : rtl
                        ? '日漫右到左：点左侧 / 按 ← / 滚轮下滚 / 向右拖拽 = 下一页；双击可 2.2x 精准放大或复原。'
                        : '左到右：点右侧 / 按 → / 滚轮下滚 / 向左拖拽 = 下一页；双击可 2.2x 精准放大或复原。',
                    style: Theme.of(sheetContext).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (mounted && wasRtl != _preferredRtl) _flashDirection();
  }

  Future<void> _showChaptersSheet(BuildContext context) {
    final List<MangaChapter> chapters = _chapters;
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.65,
          ),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            itemCount: chapters.length,
            itemBuilder: (context, i) => ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              selected: i == _chapterIndex,
              selectedTileColor: context.gemiColors.subtleSurface,
              selectedColor: context.gemiColors.readableAccent,
              title: Text(chapters[i].title),
              trailing: i == _chapterIndex
                  ? const Icon(FLucideIcons.check, size: 16)
                  : null,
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

/// 支持双击 2.2x 平滑放大/复原与双指缩放的单页/双页漫画画布。
class _ZoomableSpread extends StatefulWidget {
  const _ZoomableSpread({
    super.key,
    required this.child,
    required this.onZoomChanged,
    required this.zoomRequest,
    required this.index,
  });

  final Widget child;
  final ValueChanged<bool> onZoomChanged;
  final int index;
  final ValueNotifier<_ZoomRequest?> zoomRequest;

  @override
  State<_ZoomableSpread> createState() => _ZoomableSpreadState();
}

class _ZoomableSpreadState extends State<_ZoomableSpread>
    with SingleTickerProviderStateMixin {
  final TransformationController _controller = TransformationController();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: GemiNekoMotion.fast,
  );
  Animation<Matrix4>? _tweenAnim;
  Offset _doubleTapPosition = Offset.zero;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_notifyZoom);
    widget.zoomRequest.addListener(_handleZoom);
  }

  void _handleZoom() {
    final request = widget.zoomRequest.value;
    if (request == null || request.index != widget.index) return;
    _anim.stop();
    _zoomAtCenter(_controller, context.size!, request.step);
  }

  void _notifyZoom() {
    final bool next = _controller.value.getMaxScaleOnAxis() > 1.05;
    if (next != _zoomed) {
      _zoomed = next;
      widget.onZoomChanged(next);
    }
  }

  void _animateTo(Matrix4 target) {
    if (GemiNekoMotion.reduced(context)) {
      _controller.value = target;
      return;
    }
    _tweenAnim?.removeListener(_tickAnim);
    _tweenAnim = Matrix4Tween(
      begin: _controller.value,
      end: target,
    ).animate(CurvedAnimation(parent: _anim, curve: GemiNekoMotion.smoothOut));
    _tweenAnim!.addListener(_tickAnim);
    _anim.forward(from: 0);
  }

  void _tickAnim() {
    if (_tweenAnim != null) {
      _controller.value = _tweenAnim!.value;
    }
  }

  void _handleDoubleTap() {
    if (_controller.value.getMaxScaleOnAxis() > 1.05) {
      _animateTo(Matrix4.identity());
      return;
    }
    const double scale = 2.2;
    final Offset p = _doubleTapPosition;
    final Matrix4 zoomed = Matrix4.identity()
      ..translateByDouble(-p.dx * (scale - 1), -p.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    _animateTo(zoomed);
  }

  @override
  void dispose() {
    _tweenAnim?.removeListener(_tickAnim);
    widget.zoomRequest.removeListener(_handleZoom);
    _anim.dispose();
    _controller.removeListener(_notifyZoom);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTapDown: (TapDownDetails d) =>
          _doubleTapPosition = d.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: _PinchOnlyZoomViewer(
        transformationController: _controller,
        minScale: 1.0,
        maxScale: 3.0,
        panEnabled: _zoomed,
        child: widget.child,
      ),
    );
  }
}

/// 仅响应多指捏合与触控板捏合的缩放容器，彻底屏蔽鼠标滚轮触发 InteractiveViewer 误缩放，
/// 同时在未缩放/未捏合时不与内层条漫 ListView 争夺单指滚动手势，避免滑动卡顿与撕裂。
class _PinchOnlyZoomViewer extends StatefulWidget {
  const _PinchOnlyZoomViewer({
    required this.transformationController,
    required this.minScale,
    required this.maxScale,
    required this.panEnabled,
    required this.child,
  });

  final TransformationController transformationController;
  final double minScale;
  final double maxScale;
  final bool panEnabled;
  final Widget child;

  @override
  State<_PinchOnlyZoomViewer> createState() => _PinchOnlyZoomViewerState();
}

class _PinchOnlyZoomViewerState extends State<_PinchOnlyZoomViewer> {
  final Set<int> _touchPointers = <int>{};
  double _trackpadBaseScale = 1.0;
  bool _trackpadPinching = false;

  bool get _touchPinchActive => _touchPointers.length >= 2;

  bool _isTouchPointer(PointerEvent event) =>
      event.kind == PointerDeviceKind.touch ||
      event.kind == PointerDeviceKind.stylus ||
      event.kind == PointerDeviceKind.invertedStylus;

  void _onPointerDown(PointerDownEvent event) {
    if (!_isTouchPointer(event)) return;
    final bool wasPinch = _touchPinchActive;
    _touchPointers.add(event.pointer);
    if (_touchPinchActive != wasPinch && mounted) {
      setState(() {});
    }
  }

  void _onPointerEnd(PointerEvent event) {
    if (_touchPointers.isEmpty) return;
    final bool wasPinch = _touchPinchActive;
    _touchPointers.remove(event.pointer);
    if (_touchPinchActive != wasPinch && mounted) {
      setState(() {});
    }
  }

  void _onTrackpadStart(PointerPanZoomStartEvent event) {
    _trackpadBaseScale = widget.transformationController.value
        .getMaxScaleOnAxis();
    _trackpadPinching = false;
  }

  void _onTrackpadUpdate(PointerPanZoomUpdateEvent event) {
    // 仅响应真实双指捏合（scale 偏离 1.0）；双指滚动画布交给内层 ListView 处理。
    if (!_trackpadPinching && (event.scale - 1.0).abs() < 0.02) {
      return;
    }
    _trackpadPinching = true;
    final Size? viewport = context.size;
    if (viewport == null || viewport.isEmpty) return;
    final double targetScale = (_trackpadBaseScale * event.scale).clamp(
      widget.minScale,
      widget.maxScale,
    );
    final Offset focal = event.localPosition;
    final Offset sceneFocal = widget.transformationController.toScene(focal);
    final Offset origin = focal - sceneFocal * targetScale;
    widget.transformationController.value = Matrix4.identity()
      ..translateByDouble(
        origin.dx.clamp(viewport.width * (1 - targetScale), 0.0),
        origin.dy.clamp(viewport.height * (1 - targetScale), 0.0),
        0,
        1,
      )
      ..scaleByDouble(targetScale, targetScale, 1, 1);
  }

  void _onTrackpadEnd(PointerPanZoomEndEvent event) {
    _trackpadPinching = false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      onPointerPanZoomStart: _onTrackpadStart,
      onPointerPanZoomUpdate: _onTrackpadUpdate,
      onPointerPanZoomEnd: _onTrackpadEnd,
      child: InteractiveViewer(
        transformationController: widget.transformationController,
        minScale: widget.minScale,
        maxScale: widget.maxScale,
        panEnabled: widget.panEnabled,
        scaleEnabled: _touchPinchActive,
        trackpadScrollCausesScale: false,
        child: widget.child,
      ),
    );
  }
}

/// 条漫单页图片：记录并复用真实宽高比 + 物理像素高度对齐 + 无缝切换，
/// 防止滚出回收再回滑时高度跳变或亚像素接缝造成撕裂与闪烁。
class _WebtoonPageImage extends StatefulWidget {
  const _WebtoonPageImage({
    super.key,
    required this.provider,
    required this.pageIndex,
    required this.ink,
    required this.cachedAspectRatio,
    required this.fallbackAspectRatio,
    required this.onMetricsResolved,
    required this.onRetryPage,
    required this.onRefreshChapter,
  });

  final ImageProvider provider;
  final int pageIndex;
  final Color ink;
  final double? cachedAspectRatio;
  final double fallbackAspectRatio;
  final void Function(double ratio, double heightDelta) onMetricsResolved;
  final VoidCallback onRetryPage;
  final VoidCallback? onRefreshChapter;

  @override
  State<_WebtoonPageImage> createState() => _WebtoonPageImageState();
}

class _WebtoonPageImageState extends State<_WebtoonPageImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _aspectRatio;
  double? _lastWidth;
  double? _lastDpr;
  double? _lastRenderedHeight;

  @override
  void initState() {
    super.initState();
    _aspectRatio = widget.cachedAspectRatio;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveDimensions();
  }

  @override
  void didUpdateWidget(covariant _WebtoonPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _aspectRatio = widget.cachedAspectRatio;
      _resolveDimensions();
    } else if (_aspectRatio == null && widget.cachedAspectRatio != null) {
      _aspectRatio = widget.cachedAspectRatio;
    }
  }

  double _alignedHeightFor(double width, double ratio, double dpr) =>
      ((width / ratio) * dpr).round() / dpr;

  void _resolveDimensions() {
    final ImageStream nextStream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (nextStream.key == _stream?.key) return;
    _detachStream();
    _stream = nextStream;
    _listener = ImageStreamListener((ImageInfo info, bool synchronousCall) {
      final int w = info.image.width;
      final int h = info.image.height;
      if (w <= 0 || h <= 0) return;
      final double ratio = w / h;
      final double? width = _lastWidth;
      final double? dpr = _lastDpr;
      final double? prevHeight = _lastRenderedHeight;
      final double heightDelta =
          (width != null && dpr != null && prevHeight != null)
          ? _alignedHeightFor(width, ratio, dpr) - prevHeight
          : 0.0;
      widget.onMetricsResolved(ratio, heightDelta);
      if (!mounted) return;
      if (_aspectRatio == null || (_aspectRatio! - ratio).abs() > 0.002) {
        if (synchronousCall) {
          _aspectRatio = ratio;
        } else {
          setState(() => _aspectRatio = ratio);
        }
      }
    }, onError: (Object _, StackTrace? _) {});
    nextStream.addListener(_listener!);
  }

  void _detachStream() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detachStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        _lastWidth = width;
        _lastDpr = dpr;
        final double? ratio = _aspectRatio ?? widget.cachedAspectRatio;
        final double? alignedHeight = ratio == null || ratio <= 0
            ? null
            : _alignedHeightFor(width, ratio, dpr);
        final double fallbackHeight =
            ((width / widget.fallbackAspectRatio.clamp(0.22, 2.0)).clamp(
                      320.0,
                      1400.0,
                    ) *
                    dpr)
                .round() /
            dpr;
        final double placeholderHeight = alignedHeight ?? fallbackHeight;
        _lastRenderedHeight = alignedHeight ?? placeholderHeight;

        return Image(
          image: widget.provider,
          width: width,
          height: alignedHeight,
          alignment: Alignment.topCenter,
          fit: alignedHeight != null ? BoxFit.fill : BoxFit.fitWidth,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          frameBuilder: (
            BuildContext context,
            Widget child,
            int? frame,
            bool wasSynchronouslyLoaded,
          ) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return SizedBox(
              width: width,
              height: placeholderHeight,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      FLucideIcons.image,
                      size: 24,
                      color: widget.ink.withValues(alpha: 0.42),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '第 ${widget.pageIndex + 1} 页加载中',
                      style: TextStyle(
                        color: widget.ink.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          errorBuilder: (context, _, _) => SizedBox(
            width: width,
            height: 260,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '第 ${widget.pageIndex + 1} 页图片加载失败',
                    style: TextStyle(color: widget.ink),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.ink,
                        ),
                        onPressed: widget.onRetryPage,
                        child: const Text('重试本页'),
                      ),
                      if (widget.onRefreshChapter != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: widget.ink,
                          ),
                          onPressed: widget.onRefreshChapter,
                          child: const Text('刷新本话'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
        Paint()
          ..color = accent.withValues(alpha: i == 0 ? 0.92 : 0.14 + i * 0.08),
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
