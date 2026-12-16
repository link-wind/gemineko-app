import 'dart:convert';

import '../../protocols/maccms/subscription_parser.dart';

typedef Tombstones = Map<String, Map<String, int>>;
typedef SourceAliases = Map<String, SourceAlias>;

const tombstoneKey = 'sync_tombstones';
const sourceAliasKey = 'sync_source_aliases';
const tombstoneLifetime = Duration(days: 90);

final RegExp _sourceKeyRe = RegExp(r'^[a-zA-Z0-9_-]+$');

/// 持久化片源别名记录：记录旧标识合并到目标规范标识时的对应关系及含协议的规范化身份，
/// 保证离线设备跨轮上线后仍可识别已合并/已删除的旧标识，防止删除复活或误伤同名不同源。
class SourceAlias {
  const SourceAlias({
    required this.target,
    required this.url,
    required this.updatedAt,
  });

  final String target;
  final String url;
  final int updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'target': target,
    'url': url,
    'updatedAt': updatedAt,
  };
}

Tombstones parseTombstones(String raw, int now) {
  final root = jsonDecode(raw) as Map<String, dynamic>;
  final result = <String, Map<String, int>>{};
  for (final entry in root.entries) {
    if (!const [
      'sources',
      'favorites',
      'history',
      'repositories',
    ].contains(entry.key)) {
      throw const FormatException('未知删除记录类型');
    }
    final items = (entry.value as Map<String, dynamic>).cast<String, int>();
    for (final item in items.entries) {
      final validKey =
          entry.key == 'sources' || entry.key == 'repositories'
          ? _sourceKeyRe
          : RegExp(r'^[a-zA-Z0-9_-]+:.+');
      if (!validKey.hasMatch(item.key) || item.value < 0) {
        throw const FormatException('删除记录无效');
      }
      if (item.value >= now - tombstoneLifetime.inMilliseconds) {
        (result[entry.key] ??= {})[item.key] = item.value;
      }
    }
  }
  return result;
}

SourceAliases parseSourceAliases(String raw, int now) {
  final root = jsonDecode(raw) as Map<String, dynamic>;
  final result = <String, SourceAlias>{};
  for (final entry in root.entries) {
    if (!_sourceKeyRe.hasMatch(entry.key)) {
      throw const FormatException('片源别名键无效');
    }
    final map = entry.value as Map<String, dynamic>;
    final String target = map['target'] as String;
    final rawUrl = map['url'] as String;
    final String url = rawUrl.startsWith('kazumi:')
        ? SubscriptionParser.sourceIdentity(rawUrl.substring(7), 'kazumi')
        : SubscriptionParser.sourceIdentity(rawUrl, 'maccms');
    final int updatedAt = map['updatedAt'] as int;
    if (!_sourceKeyRe.hasMatch(target) ||
        target == entry.key ||
        url.isEmpty ||
        updatedAt < 0) {
      throw const FormatException('片源别名记录无效');
    }
    if (updatedAt >= now - tombstoneLifetime.inMilliseconds) {
      result[entry.key] = SourceAlias(
        target: target,
        url: url,
        updatedAt: updatedAt,
      );
    }
  }
  return result;
}

String encodeSourceAliases(SourceAliases aliases) => jsonEncode({
  for (final entry in aliases.entries) entry.key: entry.value.toJson(),
});
