import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/danmaku/danmaku_model.dart';
import '../../core/danmaku/danmaku_timeline.dart';

class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({
    super.key,
    required this.position,
    required this.items,
    required this.config,
    required this.playing,
    required this.rate,
  });
  final ValueListenable<Duration> position;
  final List<DanmakuItem> items;
  final DanmakuConfig config;
  final bool playing;
  final double rate;
  @override
  State<DanmakuOverlay> createState() => DanmakuOverlayState();
}

class DanmakuOverlayState extends State<DanmakuOverlay>
    with SingleTickerProviderStateMixin {
  final _cache = _TextCache();
  @visibleForTesting
  int get cachedPainters => _cache._painters.length;
  @visibleForTesting
  int get releasedPainters => _cache.released;
  final clock = ValueNotifier(Duration.zero);
  late DanmakuTimeline timeline;
  late final Ticker ticker = createTicker(_tick);
  Duration? anchor;
  @override
  void initState() {
    super.initState();
    timeline = DanmakuTimeline(List.unmodifiable(widget.items));
    widget.position.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items) ||
        !listEquals(timeline.items, widget.items)) {
      timeline = DanmakuTimeline(List.unmodifiable(widget.items));
    }
    if (oldWidget.position != widget.position) {
      oldWidget.position.removeListener(_sync);
      widget.position.addListener(_sync);
    }
    if (oldWidget.position != widget.position ||
        oldWidget.playing != widget.playing ||
        oldWidget.rate != widget.rate) {
      _sync();
    }
  }

  void _sync() {
    clock.value = widget.position.value;
    anchor = null;
    if (widget.playing && !ticker.isActive) ticker.start();
    if (!widget.playing && ticker.isActive) ticker.stop();
  }

  // 解码器进度回调间按帧插值，长时间无回调时冻结，避免缓冲时漂移。
  void _tick(Duration elapsed) {
    anchor ??= elapsed;
    final delta = elapsed - anchor!;
    if (delta > const Duration(milliseconds: 500)) {
      ticker.stop();
      return;
    }
    clock.value = widget.position.value + delta * widget.rate;
  }

  @override
  void dispose() {
    widget.position.removeListener(_sync);
    ticker.dispose();
    clock.dispose();
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _Painter(clock, timeline, widget.config, _cache),
      ),
    ),
  );
}

class _TextCache {
  int released = 0;
  final _painters = <(String, double, int?, double), TextPainter>{};
  TextPainter get(String text, double size, int? rgb, double alpha) {
    final key = (text, size, rgb, alpha);
    final old = _painters.remove(key);
    if (old != null) return _painters[key] = old;
    if (_painters.length >= 200) {
      _painters.remove(_painters.keys.first)!.dispose();
      released++;
    }
    final paint = Paint()
      ..color = Color(0xff000000 | (rgb ?? 0)).withValues(alpha: alpha);
    if (rgb == null) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round;
    }
    return _painters[key] = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          height: 1.3,
          fontWeight: FontWeight.w600,
          foreground: paint,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
  }

  double measure(String text, double size) => get(text, size, null, 1).width;
  void dispose() {
    for (final painter in _painters.values) {
      painter.dispose();
      released++;
    }
    _painters.clear();
  }
}

class _Painter extends CustomPainter {
  _Painter(this.clock, this.timeline, this.config, this.cache)
    : super(repaint: clock);
  final ValueListenable<Duration> clock;
  final DanmakuTimeline timeline;
  final DanmakuConfig config;
  final _TextCache cache;
  @override
  void paint(Canvas canvas, Size size) {
    final items = timeline.layout(
      positionSec: clock.value.inMicroseconds / 1e6,
      width: size.width,
      height: size.height,
      config: config,
      measureText: cache.measure,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final row in items) {
      final offset = Offset(row.x, row.y + 2);
      cache
          .get(row.item.text, config.fontSize, null, row.alpha)
          .paint(canvas, offset);
      cache
          .get(row.item.text, config.fontSize, row.item.colorValue, row.alpha)
          .paint(canvas, offset);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.timeline != timeline || old.config != config || old.clock != clock;
}
