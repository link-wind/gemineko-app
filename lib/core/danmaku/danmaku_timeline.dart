import 'dart:math';

import 'danmaku_model.dart';

class PositionedDanmaku {
  const PositionedDanmaku(
    this.item,
    this.x,
    this.y,
    this.width,
    this.alpha,
    this.track,
  );
  final DanmakuItem item;
  final double x, y, width, alpha;
  final int track;
}

typedef _Entry = ({
  DanmakuItem item,
  double width,
  int track,
  double endSec,
  int order,
});
typedef DanmakuMeasure = double Function(String text, double fontSize);

/// 固定和滚动各自等时长，因此各组的入场和离场均单调，二分后线性归并活跃项。
class DanmakuPreparedLayout {
  DanmakuPreparedLayout._(
    this._scroll,
    this._fixed,
    this._width,
    this._line,
    this._config,
  );
  final List<_Entry> _scroll, _fixed;
  final double _width, _line;
  final DanmakuConfig _config;

  factory DanmakuPreparedLayout({
    required List<DanmakuItem> items,
    required double width,
    required double height,
    required DanmakuConfig config,
    required DanmakuMeasure measureWidth,
  }) {
    final line = config.fontSize * 1.4 + 4;
    if (items.isEmpty || width <= 0 || height <= 0) {
      return DanmakuPreparedLayout._(const [], const [], width, line, config);
    }
    final tracks = max(1, (height * config.areaRatio / line).floor());
    final lanes = List<_Entry?>.filled(tracks, null);
    final scroll = <_Entry>[], fixed = <_Entry>[];
    final blocked = config.blockKeywords.map((s) => s.toLowerCase()).toSet();
    final ordered = items.indexed.toList()
      ..sort((a, b) {
        final cmp = a.$2.timeSec.compareTo(b.$2.timeSec);
        return cmp == 0 ? a.$1.compareTo(b.$1) : cmp;
      });
    int order = 0;
    for (final (_, item) in ordered) {
      if (!item.timeSec.isFinite || !DanmakuItem.validText(item.text)) continue;
      if (!switch (item.type) {
        DanmakuType.scroll => config.showScroll,
        DanmakuType.top => config.showTop,
        DanmakuType.bottom => config.showBottom,
      }) {
        continue;
      }
      if (blocked.isNotEmpty && blocked.any(item.text.toLowerCase().contains)) {
        continue;
      }
      final scrolling = item.type == DanmakuType.scroll;
      double? w;
      for (int i = 0; i < tracks; i++) {
        final track = item.type == DanmakuType.bottom ? tracks - 1 - i : i;
        final prev = lanes[track];
        if (prev != null && prev.endSec > item.timeSec) {
          if (!scrolling || prev.item.type != DanmakuType.scroll) continue;
          // 在两条轨迹重叠的首尾各检查一次最小间隔，防止追尾。
          final elapsed = (item.timeSec - prev.item.timeSec) / config.speedSec;
          if (elapsed * (width + prev.width) < prev.width + 4) continue;
          w ??= measureWidth(item.text, config.fontSize);
          if (elapsed * (width + w) < w + 4) continue;
        }
        w ??= measureWidth(item.text, config.fontSize);
        final entry = (
          item: item,
          width: w,
          track: track,
          endSec: item.timeSec + (scrolling ? config.speedSec : 4.0),
          order: order++,
        );
        lanes[track] = entry;
        (scrolling ? scroll : fixed).add(entry);
        break;
      }
    }
    return DanmakuPreparedLayout._(
      List.unmodifiable(scroll),
      List.unmodifiable(fixed),
      width,
      line,
      config,
    );
  }

  static int _firstActive(List<_Entry> entries, double t) {
    int lo = 0, hi = entries.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (entries[mid].endSec <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  List<PositionedDanmaku> layoutAt(double positionSec, {double? opacity}) {
    if (!_config.enabled || !positionSec.isFinite) return const [];
    int i = _firstActive(_scroll, positionSec),
        j = _firstActive(_fixed, positionSec);
    final result = <PositionedDanmaku>[];
    while (i < _scroll.length || j < _fixed.length) {
      final scrolling =
          j == _fixed.length ||
          i < _scroll.length && _scroll[i].order < _fixed[j].order;
      final e = scrolling ? _scroll[i++] : _fixed[j++];
      if (e.item.timeSec > positionSec) break;
      result.add(
        PositionedDanmaku(
          e.item,
          scrolling
              ? _width -
                    (positionSec - e.item.timeSec) *
                        (_width + e.width) /
                        _config.speedSec
              : (_width - e.width) / 2,
          e.track * _line,
          e.width,
          opacity ?? _config.opacity,
          e.track,
        ),
      );
    }
    return result;
  }
}

/// 输入列表为不可变快照。仅布局参数、测量器或尺寸变化时重建，透明度无需重排。
class DanmakuTimeline {
  DanmakuTimeline(this.items);
  final List<DanmakuItem> items;
  Object? _key;
  List<String> _words = const [];
  late DanmakuPreparedLayout _prepared;
  List<PositionedDanmaku> layout({
    required double positionSec,
    required double width,
    required double height,
    required DanmakuConfig config,
    required DanmakuMeasure measureText,
  }) {
    if (!config.enabled) return const [];
    final key = (
      width,
      height,
      config.fontSize,
      config.areaRatio,
      config.speedSec,
      config.showScroll,
      config.showTop,
      config.showBottom,
      measureText,
    );
    final words = config.blockKeywords;
    if (key != _key ||
        !identical(words, _words) &&
            (words.length != _words.length ||
                words.indexed.any((e) => e.$2 != _words[e.$1]))) {
      _prepared = DanmakuPreparedLayout(
        items: items,
        width: width,
        height: height,
        config: config,
        measureWidth: measureText,
      );
      _key = key;
    }
    _words = words;
    return _prepared.layoutAt(positionSec, opacity: config.opacity);
  }
}
