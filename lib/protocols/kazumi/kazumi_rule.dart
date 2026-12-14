import 'dart:convert';

/// 仅保留声明式规则白名单，额外脚本、Cookie 和任意请求头不会进入快照。
class KazumiRule {
  KazumiRule._(this._fields);
  final Map<String, dynamic> _fields;
  Object? get api => _fields['api'];
  Object? get type => _fields['type'];
  Object? get version => _fields['version'];
  String get name => _fields['name'];
  String get baseURL => _fields['baseURL'];
  String get searchURL => _fields['searchURL'];
  String get searchList => _fields['searchList'];
  String get searchName => _fields['searchName'];
  String get searchResult => _fields['searchResult'];
  String get chapterRoads => _fields['chapterRoads'];
  String get chapterResult => _fields['chapterResult'];
  String get userAgent => _fields['userAgent'] ?? '';
  String get referer => _fields['referer'] ?? '';
  bool get usePost => _fields['usePost'] ?? false;
  bool get muliSources => _fields['muliSources'] ?? false;
  bool get useWebview => _fields['useWebview'] ?? false;
  bool get useNativePlayer => _fields['useNativePlayer'] ?? true;
  Map<String, String> get headers => {
    if (userAgent.isNotEmpty) 'User-Agent': userAgent,
    if (referer.isNotEmpty) 'Referer': referer,
  };
  String toCanonicalJson() => KazumiRuleParser._checkedJson(_fields);
}

abstract final class KazumiRuleParser {
  static const maxBytes = 64 * 1024;
  static Uri? httpUri(String raw, {Uri? base}) {
    if (raw.isEmpty ||
        RegExp(
          r'^(?:https?:)?//[^/?#]*@|%(?![a-fA-F0-9]{2})',
          caseSensitive: false,
        ).hasMatch(raw) ||
        RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) {
      return null;
    }
    try {
      final uri = base == null ? Uri.parse(raw) : base.resolve(raw);
      if (!{'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.port < 1 ||
          uri.port > 65535 ||
          uri.userInfo.isNotEmpty ||
          uri.authority.contains('@')) {
        return null;
      }
      return uri;
    } on FormatException {
      return null;
    }
  }

  static KazumiRule fromJson(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      throw const FormatException('Kazumi 规则超过 64 KiB');
    }
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Kazumi 规则 JSON 无效');
    }
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Kazumi 规则必须为对象');
    }
    return parseRule(data);
  }

  static KazumiRule? tryParseRule(Map<String, dynamic> map) {
    try {
      return parseRule(map);
    } on FormatException {
      return null;
    }
  }

  static String _checkedJson(Map<String, dynamic> map) {
    final String encoded;
    try {
      encoded = jsonEncode(map);
    } on JsonUnsupportedObjectError {
      throw const FormatException('Kazumi 规则含无法序列化的值');
    }
    if (utf8.encode(encoded).length > maxBytes) {
      throw const FormatException('Kazumi 规则超过 64 KiB');
    }
    return encoded;
  }

  static KazumiRule parseRule(Map<String, dynamic> map) {
    if (map.values.any((v) => v is num && !v.isFinite)) {
      throw const FormatException('Kazumi 规则数字必须有限');
    }
    _checkedJson(map);
    final fields = <String, dynamic>{};
    for (final key in ['api', 'type', 'version']) {
      final value = map[key];
      if (value is String || value is num) fields[key] = value;
    }
    for (final key in [
      'name',
      'baseURL',
      'searchURL',
      'searchList',
      'searchName',
      'searchResult',
      'chapterRoads',
      'chapterResult',
    ]) {
      final value = map[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Kazumi 缺少有效的 $key');
      }
      fields[key] = value.trim();
    }
    for (final key in ['userAgent', 'referer']) {
      final value = map[key];
      if (value == null || value == '') continue;
      if (value is! String || RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
        throw FormatException('Kazumi $key 无效');
      }
      fields[key] = value.trim();
    }
    for (final key in ['baseURL', 'searchURL', 'referer']) {
      if (fields[key] != null && httpUri(fields[key]) == null) {
        throw FormatException('Kazumi $key 必须是无内嵌凭据的 HTTP(S) 地址');
      }
    }
    final search = fields['searchURL'] as String;
    if (!search.split('#').first.contains('@keyword')) {
      throw const FormatException('Kazumi searchURL 缺少 @keyword');
    }
    for (final key in [
      'muliSources',
      'useWebview',
      'useNativePlayer',
      'usePost',
    ]) {
      if (map[key] == null) continue;
      fields[key] = switch (map[key]) {
        true || 1 || '1' || 'true' => true,
        false || 0 || '0' || 'false' => false,
        _ => throw FormatException('Kazumi $key 必须为布尔值'),
      };
    }
    final rule = KazumiRule._(Map.unmodifiable(fields));
    rule.toCanonicalJson();
    return rule;
  }
}
