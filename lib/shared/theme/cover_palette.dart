/// 零依赖封面主色提取与沉浸氛围光容器。
///
/// 通过 Flutter 原生 `ResizeImage` + `ui.Image.toByteData(rawRgba)` 在低分辨率
/// （默认 24×24）上采样封面主色，偏向高饱和度影视/漫画主视觉色，规避黑边与纯白底。
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../widgets/proxied_image.dart';

/// 从 RGBA 字节缓冲中提取偏向高饱和度的主色，并将明度与饱和度收敛到适合氛围光的区间。
Color? extractDominantColorFromRgba(Uint8List rgba, int width, int height) {
  final int pixelCount = width * height;
  if (pixelCount <= 0 || rgba.length < pixelCount * 4) return null;

  // 量化到 4-bit / 通道 (4096 桶)，避免微小噪声分散主色权重。
  final Map<int, _ColorBucket> buckets = <int, _ColorBucket>{};
  double fallbackR = 0;
  double fallbackG = 0;
  double fallbackB = 0;
  double fallbackWeight = 0;

  for (int i = 0; i < pixelCount; i++) {
    final int offset = i * 4;
    final int a = rgba[offset + 3];
    if (a < 180) continue;

    final int r = rgba[offset];
    final int g = rgba[offset + 1];
    final int b = rgba[offset + 2];

    final double rf = r / 255.0;
    final double gf = g / 255.0;
    final double bf = b / 255.0;
    final double maxC = rf > gf ? (rf > bf ? rf : bf) : (gf > bf ? gf : bf);
    final double minC = rf < gf ? (rf < bf ? rf : bf) : (gf < bf ? gf : bf);
    final double lightness = (maxC + minC) * 0.5;
    final double delta = maxC - minC;
    final double saturation = delta == 0
        ? 0
        : delta / (1.0 - (2.0 * lightness - 1.0).abs()).clamp(0.001, 1.0);

    // 始终记录有效非极暗/极亮像素作为灰度封面兜底。
    if (lightness > 0.10 && lightness < 0.92) {
      fallbackR += r;
      fallbackG += g;
      fallbackB += b;
      fallbackWeight += 1.0;
    }

    // 过滤纯黑信箱边与高亮白边，保留有色相贡献的像素。
    if (lightness < 0.08 || lightness > 0.92 || saturation < 0.14) continue;

    final double weight =
        (0.35 + saturation * 1.65) * (1.0 - (lightness - 0.50).abs() * 0.65);
    final int key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
    final _ColorBucket bucket = buckets.putIfAbsent(key, _ColorBucket.new);
    bucket.rSum += r * weight;
    bucket.gSum += g * weight;
    bucket.bSum += b * weight;
    bucket.weight += weight;
  }

  Color? raw;
  if (buckets.isNotEmpty) {
    _ColorBucket? best;
    for (final _ColorBucket b in buckets.values) {
      if (best == null || b.weight > best.weight) {
        best = b;
      }
    }
    if (best != null && best.weight > 0) {
      raw = Color.fromARGB(
        255,
        (best.rSum / best.weight).round().clamp(0, 255),
        (best.gSum / best.weight).round().clamp(0, 255),
        (best.bSum / best.weight).round().clamp(0, 255),
      );
    }
  } else if (fallbackWeight > 0) {
    raw = Color.fromARGB(
      255,
      (fallbackR / fallbackWeight).round().clamp(0, 255),
      (fallbackG / fallbackWeight).round().clamp(0, 255),
      (fallbackB / fallbackWeight).round().clamp(0, 255),
    );
  }

  if (raw == null) return null;
  final HSLColor hsl = HSLColor.fromColor(raw);
  return hsl
      .withSaturation(hsl.saturation.clamp(0.32, 0.82))
      .withLightness(hsl.lightness.clamp(0.42, 0.62))
      .toColor();
}

class _ColorBucket {
  double rSum = 0;
  double gSum = 0;
  double bSum = 0;
  double weight = 0;
}

class _PaletteCache {
  static const int _maxEntries = 64;
  static final LinkedHashMap<String, Color?> _entries =
      LinkedHashMap<String, Color?>();

  static bool contains(String key) => _entries.containsKey(key);

  static Color? get(String key) {
    if (!_entries.containsKey(key)) return null;
    final Color? value = _entries.remove(key);
    _entries[key] = value;
    return value;
  }

  static void put(String key, Color? color) {
    _entries.remove(key);
    _entries[key] = color;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  static void clear() => _entries.clear();
}

/// 仅供测试清理取色缓存。
void clearCoverPaletteCacheForTest() => _PaletteCache.clear();

/// 从任意 `ImageProvider` 低分辨率采样主色，返回可主动取消的采样句柄。
///
/// 在组件卸载时调用 `cancel()` 会立即移除 `ImageStreamListener`，不遗留任何异步定时器。
class CoverPaletteHandle {
  CoverPaletteHandle._(this.future, this._cancel);

  final Future<Color?> future;
  final VoidCallback _cancel;

  void cancel() => _cancel();
}

/// 启动封面主色采样（命中缓存时同步返回已完成 Future）。
CoverPaletteHandle startCoverPaletteSample(
  ImageProvider provider, {
  required String cacheKey,
  int sampleSize = 24,
}) {
  if (cacheKey.isEmpty) {
    return CoverPaletteHandle._(Future<Color?>.value(null), () {});
  }
  if (_PaletteCache.contains(cacheKey)) {
    return CoverPaletteHandle._(
      Future<Color?>.value(_PaletteCache.get(cacheKey)),
      () {},
    );
  }

  final Completer<Color?> completer = Completer<Color?>();
  final ImageStream stream = ResizeImage(
    provider,
    width: sampleSize,
    height: sampleSize,
    allowUpscaling: false,
  ).resolve(ImageConfiguration.empty);

  bool detached = false;
  late final ImageStreamListener listener;

  void detach() {
    if (detached) return;
    detached = true;
    stream.removeListener(listener);
  }

  void finish(Color? color) {
    detach();
    if (!completer.isCompleted) {
      completer.complete(color);
    }
  }

  listener = ImageStreamListener((ImageInfo info, bool _) async {
    detach();
    try {
      final ByteData? data = await info.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (data == null) {
        finish(null);
        return;
      }
      final Color? color = extractDominantColorFromRgba(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        info.image.width,
        info.image.height,
      );
      _PaletteCache.put(cacheKey, color);
      finish(color);
    } catch (_) {
      finish(null);
    } finally {
      info.dispose();
    }
  }, onError: (_, _) => finish(null));

  stream.addListener(listener);
  return CoverPaletteHandle._(completer.future, () => finish(null));
}

/// 从任意 `ImageProvider` 低分辨率采样主色，失败返回 `null`。
Future<Color?> sampleCoverPalette(
  ImageProvider provider, {
  required String cacheKey,
  int sampleSize = 24,
}) => startCoverPaletteSample(
  provider,
  cacheKey: cacheKey,
  sampleSize: sampleSize,
).future;

/// 只传递已采样的颜色，避免把主题兜底色当作封面主色。
class CoverAmbientScope extends InheritedWidget {
  const CoverAmbientScope({
    super.key,
    required this.color,
    required super.child,
  });
  final Color? color;
  static Color? colorOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverAmbientScope>()?.color;
  @override
  bool updateShouldNotify(CoverAmbientScope oldWidget) =>
      color != oldWidget.color;
}

/// 沉浸详情页真实封面取色氛围光容器。
///
/// - 在 OLED 纯黑基底或用户关闭「封面氛围光」时不绘制任何径向渐变；
/// - 异步提取真实封面主色后平滑过渡，加载期间优雅回退到当前主题氛围色。
class CoverAmbientBackdrop extends ConsumerStatefulWidget {
  const CoverAmbientBackdrop({
    super.key,
    required this.coverUrl,
    required this.child,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String coverUrl;
  final Widget child;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  ConsumerState<CoverAmbientBackdrop> createState() =>
      _CoverAmbientBackdropState();
}

class _CoverAmbientBackdropState extends ConsumerState<CoverAmbientBackdrop> {
  Color? _sampledColor;
  String _lastResolvedKey = '';
  int _generation = 0;
  CoverPaletteHandle? _activeHandle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeSample();
  }

  @override
  void didUpdateWidget(covariant CoverAmbientBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl ||
        oldWidget.proxyKey != widget.proxyKey ||
        oldWidget.dio != widget.dio) {
      _maybeSample();
    }
  }

  @override
  void dispose() {
    _activeHandle?.cancel();
    _activeHandle = null;
    super.dispose();
  }

  void _maybeSample() {
    final GemiNekoThemeConfig config = ref.read(themeConfigProvider);
    final bool enabled =
        config.coverAmbientEnabled &&
        config.surfaceMode != GemiNekoSurfaceMode.oledBlack;
    final String cleanUrl = MacCmsClient.sanitizeHttpUrl(widget.coverUrl);
    if (!enabled || cleanUrl.isEmpty) {
      _activeHandle?.cancel();
      _activeHandle = null;
      _generation++;
      _sampledColor = null;
      _lastResolvedKey = '';
      return;
    }

    final PlayerAndNetworkPrefs prefs = ref.read(playerPrefsProvider);
    final bool useMetadataProxy =
        widget.dio == null &&
        shouldProxyMetadataImage(cleanUrl) &&
        prefs.proxySplitEnabled &&
        prefs.metadataProxyUrl.trim().isNotEmpty;
    final String cacheKey =
        '$cleanUrl|${widget.proxyKey ?? (useMetadataProxy ? prefs.metadataProxyUrl.trim() : 'direct')}';
    if (cacheKey == _lastResolvedKey) return;
    _lastResolvedKey = cacheKey;
    _sampledColor = null;
    final int ticket = ++_generation;

    if (_PaletteCache.contains(cacheKey)) {
      _activeHandle?.cancel();
      _activeHandle = null;
      final Color? cached = _PaletteCache.get(cacheKey);
      if (cached != _sampledColor) {
        setState(() => _sampledColor = cached);
      }
      return;
    }

    final ImageProvider provider;
    if (widget.dio != null) {
      provider = DioNetworkImage(
        cleanUrl,
        dio: widget.dio!,
        proxyKey: widget.proxyKey ?? 'custom',
        headers: widget.headers,
      );
    } else if (useMetadataProxy) {
      provider = DioNetworkImage(
        cleanUrl,
        dio: ref.read(metadataDioProvider),
        proxyKey: prefs.metadataProxyUrl.trim(),
        headers: widget.headers,
      );
    } else if (widget.headers.isNotEmpty) {
      provider = DioNetworkImage(
        cleanUrl,
        dio: ref.read(directHttpDioProvider),
        proxyKey: widget.proxyKey ?? 'direct-headers',
        headers: widget.headers,
      );
    } else {
      provider = NetworkImage(cleanUrl);
    }

    _activeHandle?.cancel();
    final CoverPaletteHandle handle = startCoverPaletteSample(
      provider,
      cacheKey: cacheKey,
    );
    _activeHandle = handle;
    unawaited(
      handle.future.then((Color? color) {
        if (!mounted || ticket != _generation) return;
        if (color != _sampledColor) {
          setState(() => _sampledColor = color);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);
    final bool showAmbient =
        config.coverAmbientEnabled &&
        config.surfaceMode != GemiNekoSurfaceMode.oledBlack;
    ref.listen(
      themeConfigProvider.select(
        (c) =>
            c.coverAmbientEnabled &&
            c.surfaceMode != GemiNekoSurfaceMode.oledBlack,
      ),
      (_, _) => _maybeSample(),
    );

    final Color targetColor = _sampledColor ?? context.gemiColors.ambientGlow;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final double peakAlpha = isDark ? 0.44 : 0.14;
    final Duration duration = GemiNekoMotion.reduced(context)
        ? Duration.zero
        : GemiNekoMotion.themeWave;

    return CoverAmbientScope(
      color: showAmbient ? _sampledColor : null,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: targetColor),
        duration: duration,
        curve: GemiNekoMotion.smoothOut,
        builder: (BuildContext context, Color? color, Widget? child) {
          final Color glow = color ?? targetColor;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: !showAmbient
                  ? null
                  : RadialGradient(
                      center: const Alignment(-0.35, -0.88),
                      radius: 1.15,
                      colors: <Color>[
                        glow.withValues(alpha: peakAlpha),
                        glow.withValues(alpha: peakAlpha * 0.35),
                        glow.withValues(alpha: 0),
                      ],
                      stops: const <double>[0.0, 0.45, 1.0],
                    ),
            ),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}
