/// 规则仓库清单与单条规则纯 Dart 解析器：
/// 兼容 Kazumi `index.json` 索引仓库（按需拉取单条 `.json` 规则）与
/// MoonTV / TVBox / LibreTV / Kazumi 合集 / 声明式漫画规则 / Base58 / Base64 聚合订阅链接。
library;

import 'dart:convert';

import '../kazumi/kazumi_rule.dart';
import '../maccms/subscription_parser.dart';
import '../manga/manga_rule.dart';
import 'rule_repository.dart';

abstract final class RuleRepositoryParser {
  static final RegExp _unsafeSegmentRe = RegExp(r'[/\\\x00-\x1f\x7f]');

  /// 解析远程仓库返回的文本（自动识别 Kazumi 索引清单、混合仓库与各类聚合订阅）。
  static RepoCatalog parseManifest(
    String rawInput, {
    required Uri manifestUri,
  }) {
    final String trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('仓库返回内容为空');
    }

    // 1. 若非 JSON 开头（例如 Base58 / Base64 编码订阅），直接交由聚合订阅解析器处理。
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      return _parseAsSubscription(trimmed, manifestUri);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (e) {
      throw FormatException('仓库 JSON 解析失败：${e.message}');
    }

    // 2. 提取可能的条目列表（顶层数组或 Kazumi/自定义清单包装对象）。
    final List<Object?>? candidateList = _extractIndexCandidateList(decoded);
    if (candidateList != null) {
      final RepoCatalog? catalog = _tryParseIndexOrMixedList(
        candidateList,
        manifestUri: manifestUri,
      );
      if (catalog != null) return catalog;
    }

    // 3. 回退到标准聚合订阅解析器（MoonTV `api_site` / TVBox `sites` / LibreTV `apis` / 单条规则）。
    return _parseAsSubscription(trimmed, manifestUri);
  }

  /// 解析单条远程规则文件（如 Kazumi `<name>.json` 或漫画单条规则 JSON）。
  static ParsedSourceSite parseSingleRule(String rawInput) {
    final SubscriptionParseResult parsed = SubscriptionParser.parseRaw(
      rawInput,
    );
    if (parsed.sites.isEmpty) {
      final String detail = parsed.rejected.isEmpty
          ? '规则文件中未包含有效片源或规则定义'
          : parsed.rejected.first.reason;
      throw FormatException('规则校验失败：$detail');
    }
    return parsed.sites.first;
  }

  static List<Object?>? _extractIndexCandidateList(Object? decoded) {
    if (decoded is List<Object?>) return decoded;
    if (decoded is Map<String, dynamic>) {
      // 标准 MoonTV / TVBox / LibreTV / 显式漫画包装先交给聚合解析器；
      // 但 `rules` / `plugins` / `items` 可能是索引列表或完整规则列表，交由混合列表解析器精准判定。
      if (decoded.containsKey('api_site') ||
          decoded.containsKey('sites') ||
          decoded.containsKey('apis') ||
          decoded.containsKey('manga_rules')) {
        return null;
      }
      for (final String key in const <String>['rules', 'plugins', 'items']) {
        final Object? list = decoded[key];
        if (list is List<Object?>) return list;
      }
    }
    return null;
  }

  static RepoCatalog? _tryParseIndexOrMixedList(
    List<Object?> list, {
    required Uri manifestUri,
  }) {
    if (list.isEmpty) {
      throw const FormatException('仓库清单为空，暂无可安装规则');
    }

    final List<RepoRuleEntry> entries = <RepoRuleEntry>[];
    final List<RejectedSourceSite> rejected = <RejectedSourceSite>[];
    final Set<String> seenIds = <String>{};
    bool hasIndex = false;
    bool hasInline = false;

    for (int i = 0; i < list.length; i++) {
      if (entries.length >= kMaxRepositoryEntries) {
        rejected.add(
          const RejectedSourceSite(
            key: 'truncation',
            reason: '仓库条目超过 $kMaxRepositoryEntries 条上限，已截断剩余条目',
          ),
        );
        break;
      }

      final Object? rawItem = list[i];
      if (rawItem is! Map<String, dynamic>) {
        rejected.add(
          RejectedSourceSite(key: '#${i + 1}', reason: '清单条目必须为 JSON 对象'),
        );
        continue;
      }

      // 优先判断是否为内联完整规则（漫画 / Kazumi / MacCMS）。
      if (_isCompleteMangaRule(rawItem)) {
        try {
          final MangaSourceRule rule = MangaRuleParser.parseRule(rawItem);
          final ParsedSourceSite site = ParsedSourceSite(
            sourceKey: _safeHostKey('manga', rule.baseURL, entries.length + 1),
            name: rule.name,
            apiUrl: rule.baseURL,
            protocol: 'manga',
            rulesJson: rule.toCanonicalJson(),
          );
          if (seenIds.add(site.identity)) {
            hasInline = true;
            entries.add(_entryFromInlineSite(site, rawMeta: rawItem));
          }
        } on FormatException catch (e) {
          rejected.add(
            RejectedSourceSite(
              key: '${rawItem['name'] ?? '#${i + 1}'}',
              reason: e.message,
            ),
          );
        }
        continue;
      }

      if (_isCompleteKazumiRule(rawItem)) {
        try {
          final KazumiRule rule = KazumiRuleParser.parseRule(rawItem);
          final ParsedSourceSite site = ParsedSourceSite(
            sourceKey: _safeHostKey('kazumi', rule.baseURL, entries.length + 1),
            name: rule.name,
            apiUrl: rule.baseURL,
            protocol: 'kazumi',
            rulesJson: rule.toCanonicalJson(),
          );
          if (seenIds.add(site.identity)) {
            hasInline = true;
            entries.add(_entryFromInlineSite(site, rawMeta: rawItem));
          }
        } on FormatException catch (e) {
          rejected.add(
            RejectedSourceSite(
              key: '${rawItem['name'] ?? '#${i + 1}'}',
              reason: e.message,
            ),
          );
        }
        continue;
      }

      if (_looksLikeMacCmsItem(rawItem)) {
        final String api = '${rawItem['api'] ?? ''}'.trim();
        final String norm = SubscriptionParser.sourceIdentity(api, 'maccms');
        if (norm.isEmpty) {
          rejected.add(
            RejectedSourceSite(
              key: '${rawItem['name'] ?? rawItem['key'] ?? '#${i + 1}'}',
              reason: 'MacCMS 接口地址无效',
            ),
          );
          continue;
        }
        if (!seenIds.add(norm)) continue;
        final String rawDetail = '${rawItem['detail'] ?? ''}'.trim();
        final String detail =
            SubscriptionParser.normalizeSourceApiUrl(rawDetail).isNotEmpty
            ? rawDetail
            : '';
        final String key = _cleanKey(
          '${rawItem['key'] ?? rawItem['id'] ?? 's${entries.length + 1}'}',
          entries.length + 1,
        );
        final String name =
            '${rawItem['name'] ?? rawItem['title'] ?? key}'.trim();
        final ParsedSourceSite site = ParsedSourceSite(
          sourceKey: key,
          name: name.isEmpty ? key : name,
          apiUrl: api,
          detailUrl: detail,
          isAdult: _asBool(rawItem['is_adult'] ?? rawItem['isAdult']) ?? false,
        );
        hasInline = true;
        entries.add(_entryFromInlineSite(site, rawMeta: rawItem));
        continue;
      }

      // 判断是否为 Kazumi / 自定义索引条目（至少含非空 name）。
      final Object? rawName = rawItem['name'];
      final String name = rawName is String ? rawName.trim() : '';
      if (name.isEmpty) {
        rejected.add(
          RejectedSourceSite(key: '#${i + 1}', reason: '缺少有效的规则名称（name）'),
        );
        continue;
      }

      final Uri? resolvedRuleUri = _resolveIndexRuleUri(
        rawItem,
        name: name,
        manifestUri: manifestUri,
      );
      if (resolvedRuleUri == null) {
        rejected.add(
          RejectedSourceSite(
            key: name,
            reason: '规则名称或链接不安全，无法生成合法的规则下载地址',
          ),
        );
        continue;
      }

      final String protocol = _inferIndexProtocol(rawItem);
      final String id = '$protocol:$resolvedRuleUri';
      if (!seenIds.add(id)) {
        rejected.add(RejectedSourceSite(key: name, reason: '规则地址重复，已跳过'));
        continue;
      }

      final String baseHintRaw = '${rawItem['baseURL'] ?? ''}'.trim();
      final String baseUrlHint =
          KazumiRuleParser.httpUri(baseHintRaw)?.toString() ?? '';

      hasIndex = true;
      entries.add(
        RepoRuleEntry(
          id: id,
          name: name,
          protocol: protocol,
          version: _parseVersion(rawItem['version']),
          author: _parseOptionalString(rawItem['author']),
          lastUpdateMs: _parseTimestampMs(
            rawItem['lastUpdate'] ?? rawItem['updatedAt'] ?? rawItem['updated'],
          ),
          useNativePlayer: _asBool(rawItem['useNativePlayer']),
          useWebview: _asBool(rawItem['useWebview']),
          baseUrlHint: baseUrlHint,
          ruleUri: resolvedRuleUri,
        ),
      );
    }

    if (entries.isEmpty) {
      final String reason = rejected.isEmpty
          ? '未识别到有效规则条目'
          : rejected.first.reason;
      throw FormatException('仓库清单解析失败：$reason');
    }

    final RepoCatalogFormat format = hasIndex && hasInline
        ? RepoCatalogFormat.mixed
        : hasIndex
        ? RepoCatalogFormat.kazumiIndex
        : RepoCatalogFormat.subscription;

    return RepoCatalog(
      format: format,
      manifestUri: manifestUri,
      entries: List<RepoRuleEntry>.unmodifiable(entries),
      rejected: List<RejectedSourceSite>.unmodifiable(rejected),
    );
  }

  static RepoCatalog _parseAsSubscription(String raw, Uri manifestUri) {
    final SubscriptionParseResult parsed = SubscriptionParser.parseRaw(raw);
    if (parsed.sites.isEmpty) {
      final String detail = parsed.rejected.isEmpty
          ? '未包含可用片源或规则'
          : parsed.rejected.first.reason;
      throw FormatException('仓库订阅解析失败：$detail');
    }
    final List<RepoRuleEntry> entries = <RepoRuleEntry>[];
    final List<RejectedSourceSite> rejected = List<RejectedSourceSite>.of(
      parsed.rejected,
    );
    for (final ParsedSourceSite site in parsed.sites) {
      if (entries.length >= kMaxRepositoryEntries) {
        rejected.add(
          const RejectedSourceSite(
            key: 'truncation',
            reason: '订阅条目超过 $kMaxRepositoryEntries 条上限，已截断剩余条目',
          ),
        );
        break;
      }
      entries.add(_entryFromInlineSite(site));
    }
    return RepoCatalog(
      format: RepoCatalogFormat.subscription,
      manifestUri: manifestUri,
      entries: List<RepoRuleEntry>.unmodifiable(entries),
      rejected: List<RejectedSourceSite>.unmodifiable(rejected),
    );
  }

  static RepoRuleEntry _entryFromInlineSite(
    ParsedSourceSite site, {
    Map<String, dynamic>? rawMeta,
  }) {
    bool? useNativePlayer;
    bool? useWebview;
    if (site.isKazumi && site.rulesJson.isNotEmpty) {
      try {
        final KazumiRule r = site.rule;
        useNativePlayer = r.useNativePlayer;
        useWebview = r.useWebview;
      } catch (_) {}
    }
    return RepoRuleEntry(
      id: site.identity,
      name: site.name,
      protocol: site.protocol,
      version: extractInstalledRuleVersion(site),
      author: rawMeta == null ? '' : _parseOptionalString(rawMeta['author']),
      lastUpdateMs: rawMeta == null
          ? null
          : _parseTimestampMs(
              rawMeta['lastUpdate'] ??
                  rawMeta['updatedAt'] ??
                  rawMeta['updated'],
            ),
      useNativePlayer:
          useNativePlayer ??
          (rawMeta == null ? null : _asBool(rawMeta['useNativePlayer'])),
      useWebview:
          useWebview ??
          (rawMeta == null ? null : _asBool(rawMeta['useWebview'])),
      baseUrlHint: site.apiUrl,
      inlineSite: site,
    );
  }

  static bool _isCompleteMangaRule(Map<String, dynamic> item) =>
      MangaRuleParser.looksLikeMangaRule(item) &&
      item['baseURL'] is String &&
      item['searchURL'] is String &&
      item['pageList'] is String;

  static bool _isCompleteKazumiRule(Map<String, dynamic> item) =>
      !MangaRuleParser.looksLikeMangaRule(item) &&
      item['baseURL'] is String &&
      item['searchURL'] is String &&
      item['chapterRoads'] is String;

  static bool _looksLikeMacCmsItem(Map<String, dynamic> item) {
    final Object? rawApi = item['api'];
    if (rawApi is! String) return false;
    final String api = rawApi.trim();
    if (api.isEmpty) return false;
    // Kazumi 规则/索引常携带 `"api": "1"` 表示规则协议版本，绝不能误判为 MacCMS 接口地址。
    if (RegExp(r'^\d+(?:\.\d+)*$').hasMatch(api)) return false;
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(api)) return true;
    return !item.containsKey('useNativePlayer') &&
        !item.containsKey('lastUpdate') &&
        !item.containsKey('file') &&
        !item.containsKey('path');
  }

  static String _inferIndexProtocol(Map<String, dynamic> item) {
    final String raw = '${item['protocol'] ?? item['type'] ?? ''}'
        .trim()
        .toLowerCase();
    if (raw == 'manga' || raw == 'comic') return 'manga';
    if (raw == 'maccms') return 'maccms';
    return 'kazumi';
  }

  static Uri? _resolveIndexRuleUri(
    Map<String, dynamic> item, {
    required String name,
    required Uri manifestUri,
  }) {
    Uri? resolved;
    final String explicitRef =
        _parseOptionalString(item['url']).isNotEmpty
            ? _parseOptionalString(item['url'])
            : _parseOptionalString(item['file']).isNotEmpty
            ? _parseOptionalString(item['file'])
            : _parseOptionalString(item['path']);

    if (explicitRef.isNotEmpty) {
      resolved = KazumiRuleParser.httpUri(explicitRef, base: manifestUri);
    } else {
      if (name == '.' || name == '..' || _unsafeSegmentRe.hasMatch(name)) {
        return null;
      }
      final String encodedFile = Uri.encodeComponent('$name.json');
      resolved = KazumiRuleParser.httpUri(encodedFile, base: manifestUri);
    }

    if (resolved == null) return null;
    // 禁止 HTTPS 仓库将单条规则降级到明文 HTTP。
    if (manifestUri.scheme == 'https' && resolved.scheme != 'https') {
      return null;
    }
    return resolved.removeFragment();
  }

  static String _parseVersion(Object? raw) {
    if (raw is String) return raw.trim();
    if (raw is num && raw.isFinite) return raw.toString();
    return '';
  }

  static String _parseOptionalString(Object? raw) =>
      raw is String ? raw.trim() : '';

  static int? _parseTimestampMs(Object? raw) {
    if (raw is int && raw > 0) {
      if (raw >= 100000000000) return raw;
      if (raw >= 100000000) return raw * 1000;
      return null;
    }
    if (raw is num && raw.isFinite && raw > 0) {
      final int v = raw.round();
      if (v >= 100000000000) return v;
      if (v >= 100000000) return v * 1000;
      return null;
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final String trimmed = raw.trim();
      final int? parsedInt = int.tryParse(trimmed);
      if (parsedInt != null) return _parseTimestampMs(parsedInt);
      final DateTime? dt = DateTime.tryParse(trimmed);
      if (dt != null) return dt.millisecondsSinceEpoch;
    }
    return null;
  }

  static bool? _asBool(Object? raw) {
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final String lower = raw.trim().toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return null;
  }

  static String _safeHostKey(String prefix, String url, int fallbackIndex) {
    final String host = Uri.tryParse(url)?.host ?? '';
    return _cleanKey('${prefix}_$host', fallbackIndex);
  }

  static String _cleanKey(String raw, int fallbackIndex) {
    final String cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'r$fallbackIndex';
    return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  }
}
