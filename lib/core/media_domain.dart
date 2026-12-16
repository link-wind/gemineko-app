/// 纯 Dart 三域内容分类与媒体归属判定（影视 / 番剧 / 漫画），不依赖 Flutter。
library;

import 'dart:convert';

/// 全站统一的三大内容媒体域：影视 / 番剧 / 漫画。
enum MediaDomain {
  cinema('影视'),
  anime('番剧'),
  manga('漫画');

  const MediaDomain(this.label);

  final String label;
}

/// 番剧 / 动漫 / 动画分类识别正则（供发现页、索引页、全局搜索与收藏归类共享）。
final RegExp animeCategoryRe = RegExp(
  '番剧|动漫|动画|卡通|国漫|日漫|美漫|欧美漫|港台漫|日韩漫|新番|里番|二次元',
);

/// 判定给定分类名是否属于动漫/番剧分类。
bool isAnimeTypeName(String typeName) =>
    animeCategoryRe.hasMatch(typeName.trim());

/// 解析持久化的媒体域名称，未知值返回 `null`。
MediaDomain? parseMediaDomain(String? raw) {
  return switch (raw?.trim()) {
    'cinema' => MediaDomain.cinema,
    'anime' => MediaDomain.anime,
    'manga' => MediaDomain.manga,
    _ => null,
  };
}

/// 仅依据确定性来源（协议或非空分类名）判定视频域；无明确依据时返回 `null`。
MediaDomain? detectExplicitVodDomain({
  required bool isKazumiSource,
  String typeName = '',
}) {
  if (isKazumiSource) return MediaDomain.anime;
  final String trimmed = typeName.trim();
  if (trimmed.isEmpty) return null;
  return isAnimeTypeName(trimmed) ? MediaDomain.anime : MediaDomain.cinema;
}

/// 按来源协议与作品分类名判定视频作品属于影视还是番剧：
/// 1. Kazumi 规则源固定归为番剧；
/// 2. 分类名命中动漫/番剧关键词归为番剧；
/// 3. 分类名非空且非动漫归为影视（不误受当前频道影响）；
/// 4. 分类名为空时仅当兜底域为番剧才归番剧，其余默认影视。
MediaDomain classifyVodDomain({
  required bool isKazumiSource,
  String typeName = '',
  MediaDomain? fallback,
}) {
  final MediaDomain? explicit = detectExplicitVodDomain(
    isKazumiSource: isKazumiSource,
    typeName: typeName,
  );
  if (explicit != null) return explicit;
  return fallback == MediaDomain.anime ? MediaDomain.anime : MediaDomain.cinema;
}

/// 判定一条视频搜索命中是否匹配目标搜索域（影视或番剧）。
bool matchesVodSearchDomain({
  required MediaDomain domain,
  required bool isKazumiSource,
  String typeName = '',
}) {
  return switch (domain) {
    MediaDomain.cinema => !isKazumiSource && !isAnimeTypeName(typeName),
    MediaDomain.anime =>
      isKazumiSource || typeName.trim().isEmpty || isAnimeTypeName(typeName),
    MediaDomain.manga => false,
  };
}

/// 本机作品媒体域缓存的最大条数上限，超出后按写入顺序淘汰最旧项。
const int kMaxTrackedItemMediaDomains = 500;

/// 解码本机作品媒体域 JSON 映射；损坏或非法条目静默忽略。
Map<String, MediaDomain> decodeItemMediaDomains(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const <String, MediaDomain>{};
  }
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) return const <String, MediaDomain>{};
    final Map<String, MediaDomain> out = <String, MediaDomain>{};
    for (final MapEntry<Object?, Object?> entry in decoded.entries) {
      if (entry.key is! String || entry.value is! String) continue;
      final String key = (entry.key! as String).trim();
      final MediaDomain? domain = parseMediaDomain(entry.value! as String);
      if (key.isNotEmpty && domain != null) {
        out[key] = domain;
      }
    }
    while (out.length > kMaxTrackedItemMediaDomains) {
      out.remove(out.keys.first);
    }
    return Map<String, MediaDomain>.unmodifiable(out);
  } catch (_) {
    return const <String, MediaDomain>{};
  }
}

/// 编码本机作品媒体域映射为紧凑 JSON 字符串。
String encodeItemMediaDomains(Map<String, MediaDomain> domains) {
  final Map<String, String> out = <String, String>{};
  final Iterable<MapEntry<String, MediaDomain>> entries =
      domains.length > kMaxTrackedItemMediaDomains
      ? domains.entries.skip(domains.length - kMaxTrackedItemMediaDomains)
      : domains.entries;
  for (final MapEntry<String, MediaDomain> entry in entries) {
    final String key = entry.key.trim();
    if (key.isEmpty) continue;
    out[key] = entry.value.name;
  }
  return jsonEncode(out);
}
