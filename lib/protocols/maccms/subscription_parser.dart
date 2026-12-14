/// 多格式外部片源订阅解析器（零内置源，仅解析用户自行导入的文本/JSON）。
///
/// 移植自 mangashelf (基线 0b72234) `CinemaSourceService.java`，统一兼容：
/// 1. MoonTV `config.json`（`{ "api_site": { key: { api, name, detail, is_adult } } }`）
/// 2. 通用 TVBox JSON（`{ "sites": [ { key, name, type: 1, api } ] }`）
/// 3. LibreTV JSON（`{ "apis": [ ... ] }` 或直接数组）
/// 4. 上述任意 JSON 的 Base58 编码文本
library;

import 'dart:convert';

import '../kazumi/kazumi_rule.dart';
import '../manga/manga_rule.dart';
import 'base58_codec.dart';

class ParsedSourceSite {
  const ParsedSourceSite({
    required this.sourceKey,
    required this.name,
    required this.apiUrl,
    this.detailUrl = '',
    this.isAdult = false,
    this.protocol = 'maccms',
    this.rulesJson = '',
  });

  final String sourceKey;
  final String name;
  final String apiUrl;
  final String detailUrl;
  final bool isAdult;
  final String protocol, rulesJson;
  bool get isKazumi => protocol == 'kazumi';
  bool get isManga => protocol == 'manga';
  KazumiRule get rule => KazumiRuleParser.fromJson(rulesJson);
  MangaSourceRule get mangaRule => MangaRuleParser.fromJson(rulesJson);
  String get identity => SubscriptionParser.sourceIdentity(apiUrl, protocol);
  @override
  bool operator ==(Object other) =>
      other is ParsedSourceSite &&
      sourceKey == other.sourceKey &&
      name == other.name &&
      apiUrl == other.apiUrl &&
      detailUrl == other.detailUrl &&
      isAdult == other.isAdult &&
      protocol == other.protocol &&
      rulesJson == other.rulesJson;
  @override
  int get hashCode => Object.hash(
    sourceKey,
    name,
    apiUrl,
    detailUrl,
    isAdult,
    protocol,
    rulesJson,
  );
}

class RejectedSourceSite {
  const RejectedSourceSite({required this.key, required this.reason});

  final String key;
  final String reason;
}

class SubscriptionParseResult {
  const SubscriptionParseResult({
    required this.format,
    required this.sites,
    required this.rejected,
  });

  final String format;
  final List<ParsedSourceSite> sites;
  final List<RejectedSourceSite> rejected;
}

class SubscriptionParser {
  SubscriptionParser._();

  static final RegExp _keyCleanRe = RegExp(r'[^a-zA-Z0-9_-]+');
  static final RegExp _maccmsHintRe = RegExp(
    r'provide/vod|api\.php',
    caseSensitive: false,
  );
  static final RegExp _badUrlCharRe = RegExp(r'[\s\\]');

  /// 统一规范化片源地址：仅折叠 scheme 与 host 大小写并去掉默认端口，
  /// 保留区分大小写的 path 与 query 语义，避免误合并不同接口路径。
  static String normalizeSourceApiUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty || _badUrlCharRe.hasMatch(trimmed)) return '';
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535) {
      return '';
    }
    final bool isDefaultPort =
        (uri.scheme == 'http' && uri.port == 80) ||
        (uri.scheme == 'https' && uri.port == 443);
    final Uri normalized = uri.replace(
      scheme: uri.scheme.toLowerCase(),
      host: uri.host.toLowerCase(),
      port: isDefaultPort ? null : uri.port,
    );
    return normalized.toString();
  }

  static String sourceIdentity(String url, String protocol) {
    final norm = normalizeSourceApiUrl(url);
    if (norm.isEmpty) return '';
    return protocol == 'maccms' ? norm : '$protocol:$norm';
  }

  /// 解析用户粘贴的 JSON、Base58 或 Base64 订阅文本。
  static SubscriptionParseResult parseRaw(String rawInput) {
    final String trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('订阅内容不能为空。');
    }

    String jsonText = trimmed;
    String format = 'json';
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      try {
        jsonText = utf8.decode(base64.decode(trimmed)).trim();
        if (!jsonText.startsWith('{') && !jsonText.startsWith('[')) {
          throw const FormatException();
        }
        format = 'base64';
      } on FormatException {
        try {
          jsonText = Base58Codec.decodeUtf8(trimmed).trim();
          format = 'base58';
        } on FormatException {
          throw const FormatException('订阅内容不是有效的 JSON、Base58 或 Base64 文本');
        }
      }
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(jsonText);
    } on FormatException catch (e) {
      throw FormatException('JSON 格式解析失败：${e.message}');
    }

    final List<ParsedSourceSite> valid = <ParsedSourceSite>[];
    final List<RejectedSourceSite> rejected = <RejectedSourceSite>[];
    final Set<String> seenKeys = <String>{};
    final Set<String> seenUrls = <String>{};

    void accept(
      String rawKey,
      String rawName,
      String rawApi,
      String rawDetail,
      bool isAdult, {
      String protocol = 'maccms',
      String rulesJson = '',
    }) {
      final String name = rawName.trim();
      final String api = rawApi.trim();
      final String detail = rawDetail.trim();
      final String key = _normalizeKey(rawKey, valid.length + 1);

      if (api.isEmpty) {
        rejected.add(RejectedSourceSite(key: key, reason: '缺少 api 地址'));
        return;
      }
      final String normUrl = sourceIdentity(api, protocol);
      if (normUrl.isEmpty) {
        rejected.add(
          RejectedSourceSite(key: key, reason: '仅支持不含空白或非法端口的标准 http/https 地址'),
        );
        return;
      }
      if (!seenUrls.add(normUrl)) {
        rejected.add(RejectedSourceSite(key: key, reason: '与同批次其他片源地址重复'));
        return;
      }

      String uniqueKey = key;
      int suffix = 2;
      while (!seenKeys.add(uniqueKey)) {
        uniqueKey = '${key}_$suffix';
        suffix++;
      }

      valid.add(
        ParsedSourceSite(
          sourceKey: uniqueKey,
          name: name.isEmpty ? uniqueKey : name,
          apiUrl: api,
          detailUrl: _isHttpUrl(detail) ? detail : '',
          isAdult: isAdult,
          protocol: protocol,
          rulesJson: rulesJson,
        ),
      );
    }

    bool hasKazumiRules = false;
    bool hasMangaRules = false;
    bool isKazumiRule(Map<String, dynamic> item) =>
        !MangaRuleParser.looksLikeMangaRule(item) &&
        const [
          'baseURL',
          'searchURL',
          'searchList',
          'chapterRoads',
        ].any(item.containsKey);

    void addMangaRule(Object? item) {
      hasMangaRules = true;
      try {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('漫画规则必须为 JSON 对象');
        }
        final MangaSourceRule rule = MangaRuleParser.parseRule(item);
        accept(
          'manga_${Uri.parse(rule.baseURL).host}',
          rule.name,
          rule.baseURL,
          '',
          false,
          protocol: 'manga',
          rulesJson: rule.toCanonicalJson(),
        );
      } on FormatException catch (e) {
        rejected.add(
          RejectedSourceSite(
            key: item is Map ? '${item['name'] ?? '漫画源'}' : '漫画源',
            reason: e.message,
          ),
        );
      }
    }

    void addKazumiRule(Object? item) {
      hasKazumiRules = true;
      try {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Kazumi 规则必须为对象');
        }
        final rule = KazumiRuleParser.parseRule(item);
        accept(
          'kazumi_${Uri.parse(rule.baseURL).host}',
          rule.name,
          rule.baseURL,
          '',
          false,
          protocol: 'kazumi',
          rulesJson: rule.toCanonicalJson(),
        );
      } on FormatException catch (e) {
        rejected.add(
          RejectedSourceSite(
            key: item is Map ? '${item['name'] ?? 'Kazumi'}' : 'Kazumi',
            reason: e.message,
          ),
        );
      }
    }

    void addList(List list) {
      for (final (i, item) in list.indexed) {
        if (item is! Map<String, dynamic>) continue;
        if (MangaRuleParser.looksLikeMangaRule(item)) {
          addMangaRule(item);
          continue;
        }
        if (isKazumiRule(item)) {
          addKazumiRule(item);
          continue;
        }
        accept(
          '${item['key'] ?? item['id'] ?? 's${i + 1}'}',
          '${item['name'] ?? item['title'] ?? '片源 ${i + 1}'}',
          '${item['api'] ?? item['url'] ?? ''}',
          '${item['detail'] ?? ''}',
          _asBool(item['is_adult'] ?? item['isAdult']),
        );
      }
    }

    if (decoded is Map<String, dynamic>) {
      if (decoded['manga_rules'] is List) {
        hasMangaRules = true;
        for (final item in decoded['manga_rules']) {
          addMangaRule(item);
        }
      }
      if (decoded['rules'] is List) {
        for (final item in decoded['rules']) {
          if (item is Map<String, dynamic> &&
              MangaRuleParser.looksLikeMangaRule(item)) {
            addMangaRule(item);
          } else {
            addKazumiRule(item);
          }
        }
      }
      if (decoded['api_site'] is Map) {
        final Map<dynamic, dynamic> apiSite =
            decoded['api_site'] as Map<dynamic, dynamic>;
        apiSite.forEach((Object? k, Object? v) {
          if (v is Map) {
            accept(
              '$k',
              '${v['name'] ?? k}',
              '${v['api'] ?? ''}',
              '${v['detail'] ?? ''}',
              _asBool(v['is_adult']),
            );
          }
        });
      } else if (decoded['sites'] is List) {
        final List<dynamic> list = decoded['sites'] as List<dynamic>;
        for (int i = 0; i < list.length; i++) {
          final Object? item = list[i];
          if (item is! Map) continue;
          if (item is Map<String, dynamic> &&
              MangaRuleParser.looksLikeMangaRule(item)) {
            addMangaRule(item);
            continue;
          }
          if (item is Map<String, dynamic> && isKazumiRule(item)) {
            addKazumiRule(item);
            continue;
          }
          final String api = '${item['api'] ?? ''}'.trim();
          final Object? typeVal = item['type'];
          final bool isJsonMacCms =
              typeVal == 1 ||
              typeVal == '1' ||
              (typeVal == null && _maccmsHintRe.hasMatch(api));
          if (!isJsonMacCms) {
            rejected.add(
              RejectedSourceSite(
                key: '${item['key'] ?? 'site_$i'}',
                reason: '跳过非 MacCMS JSON 类型站点（type=$typeVal）',
              ),
            );
            continue;
          }
          accept(
            '${item['key'] ?? 's${i + 1}'}',
            '${item['name'] ?? item['key'] ?? '片源 ${i + 1}'}',
            api,
            '${item['ext'] is String && _isHttpUrl(item['ext'] as String) ? item['ext'] : (item['detail'] ?? '')}',
            _asBool(item['is_adult'] ?? item['nsfw']),
          );
        }
      } else if (decoded['apis'] is List) {
        addList(decoded['apis'] as List);
      } else if (MangaRuleParser.looksLikeMangaRule(decoded)) {
        addMangaRule(decoded);
      } else if (isKazumiRule(decoded)) {
        addKazumiRule(decoded);
      } else if (!hasKazumiRules && !hasMangaRules) {
        throw const FormatException('未识别的片源结构：请粘贴订阅、Kazumi 或漫画规则 JSON');
      }
    } else if (decoded is List) {
      addList(decoded);
    } else {
      throw const FormatException('订阅内容必须为 JSON 对象或数组。');
    }

    final String detectedFormat = hasMangaRules && !hasKazumiRules
        ? (format == 'json' ? 'manga' : 'manga-$format')
        : hasKazumiRules
        ? (format == 'json' ? 'kazumi' : 'kazumi-$format')
        : format;

    return SubscriptionParseResult(
      format: detectedFormat,
      sites: List<ParsedSourceSite>.unmodifiable(valid),
      rejected: List<RejectedSourceSite>.unmodifiable(rejected),
    );
  }

  static String _normalizeKey(String raw, int fallbackIndex) {
    final String cleaned = raw
        .trim()
        .replaceAll(_keyCleanRe, '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 's$fallbackIndex';
    return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  }

  static bool _isHttpUrl(String raw) => normalizeSourceApiUrl(raw).isNotEmpty;

  static bool _asBool(Object? val) {
    if (val is bool) return val;
    if (val is num) return val != 0;
    if (val is String) return val.toLowerCase() == 'true' || val == '1';
    return false;
  }
}
