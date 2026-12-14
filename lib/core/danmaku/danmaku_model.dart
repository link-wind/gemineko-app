import 'dart:convert';

enum DanmakuType { scroll, top, bottom }

class DanmakuItem {
  const DanmakuItem({
    required this.timeSec,
    required this.text,
    required this.type,
    required this.colorValue,
  }) : assert(colorValue >= 0 && colorValue <= 0xffffff),
       assert(timeSec >= 0);
  static bool validText(String text) =>
      text.length <= 400 &&
      text.runes.length <= 200 &&
      utf8.encode(text).length <= 600;
  final double timeSec;
  final String text;
  final DanmakuType type;
  final int colorValue;
}

class DanmakuConfig {
  const DanmakuConfig.defaults()
    : enabled = true,
      opacity = .85,
      fontSize = 18,
      areaRatio = .55,
      speedSec = 8,
      showScroll = true,
      showTop = true,
      showBottom = true,
      blockKeywords = const [];
  DanmakuConfig({
    this.enabled = true,
    double opacity = .85,
    double fontSize = 18,
    double areaRatio = .55,
    double speedSec = 8,
    this.showScroll = true,
    this.showTop = true,
    this.showBottom = true,
    List<String> blockKeywords = const [],
  }) : opacity = _finite(opacity).clamp(.2, 1),
       fontSize = _finite(fontSize).clamp(12, 28),
       areaRatio = _finite(areaRatio).clamp(.25, 1),
       speedSec = _finite(speedSec).clamp(4, 12),
       blockKeywords = _words(blockKeywords);
  static const maxWords = 50, maxWordLength = 40;
  static double _finite(double v) {
    if (!v.isFinite) throw const FormatException('弹幕设置必须使用有限数字');
    return v;
  }

  static List<String> _words(List<String> words) {
    if (words.length > maxWords ||
        words.any((w) => w.length > 80 || w.runes.length > maxWordLength)) {
      throw const FormatException('屏蔽词最多 50 条，每条最多 40 字');
    }
    return List.unmodifiable(
      words.map((w) => w.trim()).where((w) => w.isNotEmpty).toSet(),
    );
  }

  final bool enabled, showScroll, showTop, showBottom;
  final double opacity, fontSize, areaRatio, speedSec;
  final List<String> blockKeywords;

  DanmakuConfig copyWith({
    bool? enabled,
    double? opacity,
    double? fontSize,
    double? areaRatio,
    double? speedSec,
    bool? showScroll,
    bool? showTop,
    bool? showBottom,
    List<String>? blockKeywords,
  }) => DanmakuConfig(
    enabled: enabled ?? this.enabled,
    opacity: opacity ?? this.opacity,
    fontSize: fontSize ?? this.fontSize,
    areaRatio: areaRatio ?? this.areaRatio,
    speedSec: speedSec ?? this.speedSec,
    showScroll: showScroll ?? this.showScroll,
    showTop: showTop ?? this.showTop,
    showBottom: showBottom ?? this.showBottom,
    blockKeywords: blockKeywords ?? this.blockKeywords,
  );
  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'opacity': opacity,
    'fontSize': fontSize,
    'areaRatio': areaRatio,
    'speedSec': speedSec,
    'showScroll': showScroll,
    'showTop': showTop,
    'showBottom': showBottom,
    'blockKeywords': blockKeywords,
  };
  factory DanmakuConfig.fromJson(Map<String, dynamic> m) {
    for (final key in ['enabled', 'showScroll', 'showTop', 'showBottom']) {
      if (m.containsKey(key) && m[key] is! bool) {
        throw FormatException('弹幕设置 $key 必须是布尔值');
      }
    }
    for (final key in ['opacity', 'fontSize', 'areaRatio', 'speedSec']) {
      if (m.containsKey(key) && m[key] is! num) {
        throw FormatException('弹幕设置 $key 必须是数字');
      }
    }
    final words = m['blockKeywords'];
    if (m.containsKey('blockKeywords') &&
        (words is! List ||
            words.length > maxWords ||
            words.any((v) => v is! String))) {
      throw const FormatException('屏蔽词必须是最多 50 条的字符串列表');
    }
    return DanmakuConfig(
      enabled: m['enabled'] ?? true,
      opacity: (m['opacity'] as num?)?.toDouble() ?? .85,
      fontSize: (m['fontSize'] as num?)?.toDouble() ?? 18,
      areaRatio: (m['areaRatio'] as num?)?.toDouble() ?? .55,
      speedSec: (m['speedSec'] as num?)?.toDouble() ?? 8,
      showScroll: m['showScroll'] ?? true,
      showTop: m['showTop'] ?? true,
      showBottom: m['showBottom'] ?? true,
      blockKeywords: List<String>.from(m['blockKeywords'] ?? const []),
    );
  }
}
