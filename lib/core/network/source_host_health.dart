/// 纯 Dart 按数据源严格隔离的镜像节点健康与延迟管理器。
///
/// 不同 `sourceKey` 之间完全隔离健康状态与候选节点，杜绝跨源串台或将凭据/请求头误发至无关域名。
library;

import 'dart:collection';

class _HostRecord {
  _HostRecord({this.lastLatencyMs, this.cooldownUntil});

  int? lastLatencyMs;
  DateTime? cooldownUntil;
}

class SourceHostHealth {
  SourceHostHealth({
    this.cooldownDuration = const Duration(minutes: 2),
    this.maxSources = 128,
    this.maxHostsPerSource = 32,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration cooldownDuration;
  final int maxSources;
  final int maxHostsPerSource;
  final DateTime Function() _clock;

  final LinkedHashMap<String, LinkedHashMap<String, _HostRecord>> _bySource =
      LinkedHashMap<String, LinkedHashMap<String, _HostRecord>>();

  /// 规范化 origin 键（折叠 scheme/host 大小写并去掉 http:80 / https:443 默认端口）。
  static String originKey(Uri uri) {
    final String scheme = uri.scheme.toLowerCase();
    final String host = uri.host.toLowerCase();
    final bool hasCustomPort =
        uri.hasPort &&
        !((scheme == 'http' && uri.port == 80) ||
            (scheme == 'https' && uri.port == 443));
    final String hostPart = host.contains(':') ? '[$host]' : host;
    return hasCustomPort
        ? '$scheme://$hostPart:${uri.port}'
        : '$scheme://$hostPart';
  }

  /// 将目标 [target] 的 scheme/host/port 替换为 [mirrorOrigin]，保留原始 path/query/fragment。
  static Uri rewriteOrigin(Uri target, Uri mirrorOrigin) {
    final String scheme = mirrorOrigin.scheme.toLowerCase();
    final bool hasCustomPort =
        mirrorOrigin.hasPort &&
        !((scheme == 'http' && mirrorOrigin.port == 80) ||
            (scheme == 'https' && mirrorOrigin.port == 443));
    return Uri(
      scheme: scheme,
      host: mirrorOrigin.host,
      port: hasCustomPort ? mirrorOrigin.port : null,
      path: target.path,
      query: target.hasQuery ? target.query : null,
      fragment: target.hasFragment ? target.fragment : null,
    );
  }

  /// 返回按健康状态与延迟排序的候选镜像列表，最多返回 [maxAttempts] 个。
  ///
  /// 排序优先级：
  /// 1. 未冷却且已有成功延迟记录（按延迟升序，同延迟保留声明顺序）；
  /// 2. 未冷却且尚未探测（保留声明顺序）；
  /// 3. 冷却中（按冷却到期最早优先，兜底全节点异常时仍可尝试最早失败节点）。
  List<Uri> rankCandidates({
    required String sourceKey,
    required List<Uri> candidates,
    int maxAttempts = 3,
  }) {
    if (candidates.isEmpty || maxAttempts <= 0) return const <Uri>[];
    final DateTime now = _clock();
    final LinkedHashMap<String, _HostRecord>? records = _bySource[sourceKey];

    final List<({Uri uri, int index, int tier, int sortKey})> ranked =
        <({Uri uri, int index, int tier, int sortKey})>[];
    final Set<String> seenOrigins = <String>{};

    for (int i = 0; i < candidates.length; i++) {
      final Uri uri = candidates[i];
      final String key = originKey(uri);
      if (!seenOrigins.add(key)) continue;

      final _HostRecord? rec = records?[key];
      final DateTime? until = rec?.cooldownUntil;
      final bool cooling = until != null && now.isBefore(until);
      if (cooling) {
        ranked.add((
          uri: uri,
          index: i,
          tier: 2,
          sortKey: until.millisecondsSinceEpoch,
        ));
      } else if (rec?.lastLatencyMs != null) {
        ranked.add((
          uri: uri,
          index: i,
          tier: 0,
          sortKey: rec!.lastLatencyMs!,
        ));
      } else {
        ranked.add((uri: uri, index: i, tier: 1, sortKey: i));
      }
    }

    ranked.sort((a, b) {
      final int tierCmp = a.tier.compareTo(b.tier);
      if (tierCmp != 0) return tierCmp;
      final int keyCmp = a.sortKey.compareTo(b.sortKey);
      if (keyCmp != 0) return keyCmp;
      return a.index.compareTo(b.index);
    });

    final int limit = ranked.length < maxAttempts ? ranked.length : maxAttempts;
    return List<Uri>.unmodifiable(<Uri>[
      for (int i = 0; i < limit; i++) ranked[i].uri,
    ]);
  }

  /// 记录节点成功响应及其 RTT 延迟（毫秒），立即清除冷却状态。
  void recordSuccess({
    required String sourceKey,
    required Uri origin,
    required int latencyMs,
  }) {
    final LinkedHashMap<String, _HostRecord> map = _touchSource(sourceKey);
    final String key = originKey(origin);
    map.remove(key);
    map[key] = _HostRecord(
      lastLatencyMs: latencyMs < 0 ? 0 : latencyMs,
      cooldownUntil: null,
    );
    _trimHosts(map);
  }

  /// 记录节点失败，令其进入 [cooldownDuration] 冷却期并清除过期的成功延迟。
  void recordFailure({
    required String sourceKey,
    required Uri origin,
  }) {
    final LinkedHashMap<String, _HostRecord> map = _touchSource(sourceKey);
    final String key = originKey(origin);
    map.remove(key);
    map[key] = _HostRecord(
      lastLatencyMs: null,
      cooldownUntil: _clock().add(cooldownDuration),
    );
    _trimHosts(map);
  }

  bool isInCooldown({
    required String sourceKey,
    required Uri origin,
  }) {
    final _HostRecord? rec = _bySource[sourceKey]?[originKey(origin)];
    final DateTime? until = rec?.cooldownUntil;
    return until != null && _clock().isBefore(until);
  }

  int? lastLatencyMs({
    required String sourceKey,
    required Uri origin,
  }) {
    final _HostRecord? rec = _bySource[sourceKey]?[originKey(origin)];
    if (rec == null) return null;
    if (rec.cooldownUntil != null && _clock().isBefore(rec.cooldownUntil!)) {
      return null;
    }
    return rec.lastLatencyMs;
  }

  void clearSource(String sourceKey) {
    _bySource.remove(sourceKey);
  }

  void clear() {
    _bySource.clear();
  }

  LinkedHashMap<String, _HostRecord> _touchSource(String sourceKey) {
    final LinkedHashMap<String, _HostRecord>? existing = _bySource.remove(
      sourceKey,
    );
    final LinkedHashMap<String, _HostRecord> map =
        existing ?? LinkedHashMap<String, _HostRecord>();
    _bySource[sourceKey] = map;
    while (_bySource.length > maxSources) {
      _bySource.remove(_bySource.keys.first);
    }
    return map;
  }

  void _trimHosts(LinkedHashMap<String, _HostRecord> map) {
    while (map.length > maxHostsPerSource) {
      map.remove(map.keys.first);
    }
  }
}
