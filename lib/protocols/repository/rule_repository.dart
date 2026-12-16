/// 规则仓库核心模型、URL 安全校验、版本比较与已安装状态比对（纯 Dart，零内置源）。
library;

import 'dart:convert';

import '../kazumi/kazumi_rule.dart';
import '../maccms/subscription_parser.dart';
import '../manga/manga_rule.dart';

/// AppSettings 中持久化用户自配规则仓库列表的键名（沿用 Drift schemaVersion 1）。
const String kRuleRepositoriesSettingKey = 'rule_repositories_v1';

/// 允许保存的最大规则仓库数量上限。
const int kMaxRuleRepositories = 50;

/// 单个规则仓库清单最多解析展示的规则条目上限。
const int kMaxRepositoryEntries = 500;

/// 规范化规则仓库地址：仅允许无内嵌凭据、无空白/控制字符的标准 HTTP(S) 地址，
/// 折叠 scheme 与 host 大小写、移除默认端口与 fragment，保留区分大小写的路径与查询串。
String normalizeRepositoryUrl(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final Uri? uri = KazumiRuleParser.httpUri(trimmed);
  if (uri == null) return '';
  final bool isDefaultPort =
      (uri.scheme == 'http' && uri.port == 80) ||
      (uri.scheme == 'https' && uri.port == 443);
  final Uri normalized = uri.removeFragment().replace(
    scheme: uri.scheme.toLowerCase(),
    host: uri.host.toLowerCase(),
    port: isDefaultPort ? null : uri.port,
  );
  return normalized.toString();
}

/// 基于规范化 URL 生成跨端一致的稳定仓库标识（匹配 `^[a-zA-Z0-9_-]+$`）。
String repositoryIdForUrl(String normalizedUrl) {
  int hash = 0x811c9dc5;
  for (final int unit in utf8.encode(normalizedUrl)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return 'repo_${hash.toRadixString(16).padLeft(8, '0')}';
}

/// 当用户未手动填写仓库名称时，根据规范化 URL 推导简洁易读的默认名称。
String defaultRepositoryName(String normalizedUrl) {
  final Uri? uri = Uri.tryParse(normalizedUrl);
  if (uri == null || uri.host.isEmpty) return '自定义规则仓库';
  final List<String> segments = uri.pathSegments
      .where((String s) => s.isNotEmpty)
      .toList();
  if (segments.isNotEmpty &&
      segments.last.toLowerCase() == 'index.json' &&
      segments.length >= 2) {
    final String parent = segments[segments.length - 2];
    if (parent.isNotEmpty && parent.length <= 24) {
      return '${uri.host}/$parent';
    }
  }
  return uri.host;
}

/// 用户自配的规则仓库配置（零内置默认仓库）。
class RuleRepository {
  const RuleRepository({
    required this.id,
    required this.name,
    required this.url,
    this.useProxy = true,
    this.updatedAt = 0,
  });

  factory RuleRepository.create({
    required String url,
    String name = '',
    bool useProxy = true,
    int? updatedAt,
  }) {
    final String normalized = normalizeRepositoryUrl(url);
    if (normalized.isEmpty) {
      throw const FormatException('仓库地址必须是无内嵌凭据的标准 HTTP(S) 链接');
    }
    final String trimmedName = name.trim();
    final String safeName = trimmedName.isEmpty
        ? defaultRepositoryName(normalized)
        : (trimmedName.length > 64 ? trimmedName.substring(0, 64) : trimmedName);
    final int ts = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    if (ts < 0) {
      throw const FormatException('仓库更新时间无效');
    }
    return RuleRepository(
      id: repositoryIdForUrl(normalized),
      name: safeName,
      url: normalized,
      useProxy: useProxy,
      updatedAt: ts,
    );
  }

  factory RuleRepository.fromJson(Map<String, dynamic> map) {
    final Object? rawUrl = map['url'];
    if (rawUrl is! String) {
      throw const FormatException('规则仓库缺少地址');
    }
    final String normalized = normalizeRepositoryUrl(rawUrl);
    if (normalized.isEmpty) {
      throw const FormatException('规则仓库地址无效');
    }
    final Object? rawName = map['name'];
    if (rawName != null && rawName is! String) {
      throw const FormatException('规则仓库名称类型错误');
    }
    final Object? rawUseProxy = map['useProxy'];
    if (rawUseProxy != null && rawUseProxy is! bool) {
      throw const FormatException('规则仓库代理配置类型错误');
    }
    final Object? rawUpdatedAt = map['updatedAt'];
    final int updatedAt;
    if (rawUpdatedAt == null) {
      updatedAt = 0;
    } else if (rawUpdatedAt is int && rawUpdatedAt >= 0) {
      updatedAt = rawUpdatedAt;
    } else {
      throw const FormatException('规则仓库时间无效');
    }
    final String trimmedName = (rawName as String? ?? '').trim();
    return RuleRepository(
      id: repositoryIdForUrl(normalized),
      name: trimmedName.isEmpty
          ? defaultRepositoryName(normalized)
          : (trimmedName.length > 64
                ? trimmedName.substring(0, 64)
                : trimmedName),
      url: normalized,
      useProxy: rawUseProxy as bool? ?? true,
      updatedAt: updatedAt,
    );
  }

  final String id;
  final String name;
  final String url;
  final bool useProxy;
  final int updatedAt;

  RuleRepository copyWith({
    String? name,
    String? url,
    bool? useProxy,
    int? updatedAt,
  }) {
    final String nextUrl = url == null ? this.url : normalizeRepositoryUrl(url);
    if (nextUrl.isEmpty) {
      throw const FormatException('仓库地址必须是无内嵌凭据的标准 HTTP(S) 链接');
    }
    final String nextName = (name ?? this.name).trim();
    final int nextTime = updatedAt ?? this.updatedAt;
    if (nextTime < 0) {
      throw const FormatException('仓库更新时间无效');
    }
    return RuleRepository(
      id: repositoryIdForUrl(nextUrl),
      name: nextName.isEmpty
          ? defaultRepositoryName(nextUrl)
          : (nextName.length > 64 ? nextName.substring(0, 64) : nextName),
      url: nextUrl,
      useProxy: useProxy ?? this.useProxy,
      updatedAt: nextTime,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'url': url,
    'useProxy': useProxy,
    'updatedAt': updatedAt,
  };

  @override
  bool operator ==(Object other) =>
      other is RuleRepository &&
      id == other.id &&
      name == other.name &&
      url == other.url &&
      useProxy == other.useProxy &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(id, name, url, useProxy, updatedAt);

  static String encodeList(List<RuleRepository> repos) =>
      jsonEncode(<Map<String, dynamic>>[
        for (final RuleRepository r in repos) r.toJson(),
      ]);

  /// 严格校验并反序列化规则仓库列表（供本地备份与 WebDAV 同步使用）。
  static List<RuleRepository> parseListJson(Object? decoded) {
    if (decoded == null) return const <RuleRepository>[];
    if (decoded is! List) {
      throw const FormatException('规则仓库列表格式无效');
    }
    if (decoded.length > kMaxRuleRepositories) {
      throw const FormatException('规则仓库数量超过 50 个上限');
    }
    final Set<String> seenUrls = <String>{};
    final List<RuleRepository> result = <RuleRepository>[];
    for (int i = 0; i < decoded.length; i++) {
      final Object? item = decoded[i];
      if (item is! Map<String, dynamic>) {
        throw FormatException('规则仓库第 ${i + 1} 项不是对象');
      }
      final RuleRepository repo = RuleRepository.fromJson(item);
      if (!seenUrls.add(repo.url)) {
        throw FormatException('规则仓库第 ${i + 1} 项地址重复');
      }
      result.add(repo);
    }
    return List<RuleRepository>.unmodifiable(result);
  }

  /// 容错读取本机 `AppSettings` 持久化文本（损坏时安全回落空列表，不阻断应用启动）。
  static List<RuleRepository> decodeSettings(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <RuleRepository>[];
    try {
      return parseListJson(jsonDecode(raw));
    } catch (_) {
      return const <RuleRepository>[];
    }
  }
}

/// 仓库清单类型：Kazumi 索引仓库、聚合订阅链接或混合仓库。
enum RepoCatalogFormat { kazumiIndex, subscription, mixed }

/// 仓库中的单条可安装规则条目（同时兼容按需拉取索引与内联订阅规则）。
class RepoRuleEntry {
  const RepoRuleEntry({
    required this.id,
    required this.name,
    required this.protocol,
    this.version = '',
    this.author = '',
    this.lastUpdateMs,
    this.useNativePlayer,
    this.useWebview,
    this.baseUrlHint = '',
    this.ruleUri,
    this.inlineSite,
  });

  final String id;
  final String name;
  final String protocol;
  final String version;
  final String author;
  final int? lastUpdateMs;
  final bool? useNativePlayer;
  final bool? useWebview;
  final String baseUrlHint;
  final Uri? ruleUri;
  final ParsedSourceSite? inlineSite;

  bool get isInline => inlineSite != null;
  bool get isKazumi => protocol == 'kazumi';
  bool get isManga => protocol == 'manga';
  bool get isMacCms => protocol == 'maccms';

  @override
  bool operator ==(Object other) =>
      other is RepoRuleEntry &&
      id == other.id &&
      name == other.name &&
      protocol == other.protocol &&
      version == other.version &&
      author == other.author &&
      lastUpdateMs == other.lastUpdateMs &&
      useNativePlayer == other.useNativePlayer &&
      useWebview == other.useWebview &&
      baseUrlHint == other.baseUrlHint &&
      ruleUri == other.ruleUri &&
      inlineSite == other.inlineSite;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    protocol,
    version,
    author,
    lastUpdateMs,
    useNativePlayer,
    useWebview,
    baseUrlHint,
    ruleUri,
    inlineSite,
  );
}

/// 拉取并解析完成后的规则仓库目录。
class RepoCatalog {
  const RepoCatalog({
    required this.format,
    required this.manifestUri,
    required this.entries,
    this.rejected = const <RejectedSourceSite>[],
  });

  final RepoCatalogFormat format;
  final Uri manifestUri;
  final List<RepoRuleEntry> entries;
  final List<RejectedSourceSite> rejected;
}

/// 规则条目与本机已装片源比对后的安装状态。
enum RepoRuleInstallState { notInstalled, installed, updateAvailable }

class RepoRuleMatchStatus {
  const RepoRuleMatchStatus({
    required this.state,
    this.installedSourceKey,
    this.installedVersion = '',
  });

  final RepoRuleInstallState state;
  final String? installedSourceKey;
  final String installedVersion;
}

final RegExp _versionPartSplitRe = RegExp(r'[.\-_+\s]+');
final RegExp _versionTokenRe = RegExp(r'\d+|[^\d]+');
final RegExp _digitsOnlyRe = RegExp(r'^\d+$');

String _cleanVersion(String raw) =>
    raw.trim().replaceFirst(RegExp(r'^[vV]+'), '').trim();

int _compareNumericStrings(String a, String b) {
  final String na = a.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final String nb = b.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (na.length != nb.length) return na.length.compareTo(nb.length);
  return na.compareTo(nb);
}

int _compareSegment(String a, String b) {
  if (a == b) return 0;
  final bool aNum = _digitsOnlyRe.hasMatch(a);
  final bool bNum = _digitsOnlyRe.hasMatch(b);
  if (aNum && bNum) return _compareNumericStrings(a, b);
  final List<String> ta = _versionTokenRe
      .allMatches(a)
      .map((Match m) => m.group(0)!)
      .toList();
  final List<String> tb = _versionTokenRe
      .allMatches(b)
      .map((Match m) => m.group(0)!)
      .toList();
  final int len = ta.length > tb.length ? ta.length : tb.length;
  for (int i = 0; i < len; i++) {
    final String sa = i < ta.length ? ta[i] : '';
    final String sb = i < tb.length ? tb[i] : '';
    if (sa == sb) continue;
    final bool saNum = _digitsOnlyRe.hasMatch(sa);
    final bool sbNum = _digitsOnlyRe.hasMatch(sb);
    if (saNum && sbNum) {
      final int cmp = _compareNumericStrings(sa, sb);
      if (cmp != 0) return cmp;
    } else {
      final int cmp = sa.toLowerCase().compareTo(sb.toLowerCase());
      if (cmp != 0) return cmp;
    }
  }
  return 0;
}

/// 语义化比较两个规则版本号（支持 `1.2` vs `1.10`、`v1.2.0` vs `1.2`、`2025.02` 等）。
///
/// 返回 `> 0` 表示 [remote] 新于 [local]，`< 0` 表示旧于，`0` 表示等价。
int compareRuleVersions(String remote, String local) {
  final String a = _cleanVersion(remote);
  final String b = _cleanVersion(local);
  if (a.isEmpty && b.isEmpty) return 0;
  if (a.isEmpty) return -1;
  if (b.isEmpty) return 1;
  final List<String> pa = a
      .split(_versionPartSplitRe)
      .where((String s) => s.isNotEmpty)
      .toList();
  final List<String> pb = b
      .split(_versionPartSplitRe)
      .where((String s) => s.isNotEmpty)
      .toList();
  final int maxLen = pa.length > pb.length ? pa.length : pb.length;
  for (int i = 0; i < maxLen; i++) {
    final String sa = i < pa.length ? pa[i] : '0';
    final String sb = i < pb.length ? pb[i] : '0';
    final int cmp = _compareSegment(sa, sb);
    if (cmp != 0) return cmp;
  }
  return 0;
}

/// 从已安装的片源中提取规则版本号（Kazumi / 声明式漫画规则）。
String extractInstalledRuleVersion(ParsedSourceSite site) {
  if (site.isKazumi && site.rulesJson.isNotEmpty) {
    try {
      final Object? v = KazumiRuleParser.fromJson(site.rulesJson).version;
      return v == null ? '' : '$v'.trim();
    } catch (_) {
      return '';
    }
  }
  if (site.isManga && site.rulesJson.isNotEmpty) {
    try {
      return MangaRuleParser.fromJson(site.rulesJson).version.trim();
    } catch (_) {
      return '';
    }
  }
  return '';
}

/// 将单条仓库规则与本机已安装片源列表进行比对，得出「未安装 / 已安装 / 可更新」状态。
RepoRuleMatchStatus matchRepositoryEntry(
  RepoRuleEntry entry,
  List<ParsedSourceSite> installedSites,
) {
  ParsedSourceSite? matched;
  final String targetIdentity = entry.inlineSite != null
      ? entry.inlineSite!.identity
      : (entry.baseUrlHint.isEmpty
            ? ''
            : SubscriptionParser.sourceIdentity(
                entry.baseUrlHint,
                entry.protocol,
              ));

  if (targetIdentity.isNotEmpty) {
    for (final ParsedSourceSite site in installedSites) {
      if (site.identity == targetIdentity) {
        matched = site;
        break;
      }
    }
  }

  // 标准 Kazumi index.json 不含 baseURL，按同协议与规范化名称匹配；若存在同名多源，取版本最高者避免重复误报可更新。
  if (matched == null && !entry.isInline) {
    final String needle = entry.name.trim().toLowerCase();
    for (final ParsedSourceSite site in installedSites) {
      if (site.protocol != entry.protocol) continue;
      if (site.name.trim().toLowerCase() != needle) continue;
      if (matched == null) {
        matched = site;
      } else {
        final String curV = extractInstalledRuleVersion(site);
        final String bestV = extractInstalledRuleVersion(matched);
        if (compareRuleVersions(curV, bestV) > 0) {
          matched = site;
        }
      }
    }
  }

  if (matched == null) {
    return const RepoRuleMatchStatus(state: RepoRuleInstallState.notInstalled);
  }

  final String localVersion = extractInstalledRuleVersion(matched);

  if (entry.inlineSite != null) {
    final ParsedSourceSite incoming = entry.inlineSite!;
    if (incoming.protocol == 'maccms') {
      final bool changed =
          incoming.name != matched.name ||
          incoming.detailUrl != matched.detailUrl ||
          incoming.isAdult != matched.isAdult;
      return RepoRuleMatchStatus(
        state: changed
            ? RepoRuleInstallState.updateAvailable
            : RepoRuleInstallState.installed,
        installedSourceKey: matched.sourceKey,
      );
    }
    final int versionCmp = entry.version.isNotEmpty
        ? compareRuleVersions(entry.version, localVersion)
        : 0;
    final bool contentChanged =
        incoming.rulesJson != matched.rulesJson ||
        incoming.name != matched.name;
    final bool canUpdate =
        versionCmp > 0 || (versionCmp == 0 && contentChanged);
    return RepoRuleMatchStatus(
      state: canUpdate
          ? RepoRuleInstallState.updateAvailable
          : RepoRuleInstallState.installed,
      installedSourceKey: matched.sourceKey,
      installedVersion: localVersion,
    );
  }

  final bool versionHigher =
      entry.version.isNotEmpty &&
      (localVersion.isEmpty ||
          compareRuleVersions(entry.version, localVersion) > 0);
  return RepoRuleMatchStatus(
    state: versionHigher
        ? RepoRuleInstallState.updateAvailable
        : RepoRuleInstallState.installed,
    installedSourceKey: matched.sourceKey,
    installedVersion: localVersion,
  );
}
