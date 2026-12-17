import 'dart:convert';
import 'dart:math';

import '../../core/network/dio_factory.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/repository/rule_repository.dart';
import '../backup/local_backup.dart';
import '../db/app_database.dart';
import 'tombstones.dart';

class SyncSnapshot {
  const SyncSnapshot(
    this.data, {
    this.themeUpdatedAt = 0,
    this.playerUpdatedAt = 0,
    this.tombstones = const {},
    this.sourceAliases = const {},
  });
  final LocalBackup data;
  final int themeUpdatedAt, playerUpdatedAt;
  final Tombstones tombstones;
  final SourceAliases sourceAliases;

  static Future<SyncSnapshot> read(AppDatabase db) async {
    final settings = await db.loadSettingsWithTimestamp();
    return SyncSnapshot(
      await LocalBackup.read(db),
      themeUpdatedAt: settings['theme']?.updatedAt ?? 0,
      playerUpdatedAt: settings['player']?.updatedAt ?? 0,
      tombstones: await db.loadTombstones(),
      sourceAliases: await db.loadSourceAliases(),
    );
  }

  factory SyncSnapshot.decode(String raw) {
    try {
      final data = LocalBackupCodec.importJson(raw);
      final root = jsonDecode(raw) as Map<String, dynamic>;
      final int now = DateTime.now().millisecondsSinceEpoch;
      int timestamp(String name) {
        if (!root.containsKey(name)) return 0;
        final value = root[name] as int;
        if (value < 0) throw const FormatException();
        return value;
      }

      return SyncSnapshot(
        data,
        themeUpdatedAt: timestamp('themeUpdatedAt'),
        playerUpdatedAt: timestamp('playerUpdatedAt'),
        tombstones: parseTombstones(
          root.containsKey('tombstones')
              ? jsonEncode(root['tombstones'])
              : '{}',
          now,
        ),
        sourceAliases: parseSourceAliases(
          root.containsKey('sourceAliases')
              ? jsonEncode(root['sourceAliases'])
              : '{}',
          now,
        ),
      );
    } catch (_) {
      throw const FormatException('远端快照损坏或版本不兼容，已中止同步');
    }
  }

  static String _syncableProxyUrl(String url) =>
      DioFactory.isSyncableRelayUrl(url) ? url : '';

  String encode() => jsonEncode({
    ...LocalBackupCodec.toMap(data),
    'player': LocalBackupCodec.playerJson(
      data.prefs.copyWith(
        metadataProxyUrl: _syncableProxyUrl(data.prefs.metadataProxyUrl),
      ),
    ),
    'themeUpdatedAt': themeUpdatedAt,
    'playerUpdatedAt': playerUpdatedAt,
    'tombstones': tombstones,
    if (sourceAliases.isNotEmpty)
      'sourceAliases': {
        for (final e in sourceAliases.entries) e.key: e.value.toJson(),
      },
  });

  Future<void> apply(AppDatabase db) => data.restore(
    db,
    themeUpdatedAt: themeUpdatedAt,
    playerUpdatedAt: playerUpdatedAt,
    tombstones: tombstones,
    sourceAliases: sourceAliases,
  );
}

abstract final class SyncMerger {
  static String _normUrl(Source source) =>
      SubscriptionParser.sourceIdentity(source.apiUrl, source.protocol);

  /// 稳定 32-bit FNV-1a 哈希（8 位十六进制），用于在双端同标识不同 API 冲突时生成跨端一致新标识。
  static String _shortUrlHash(String normUrl) {
    int hash = 0x811c9dc5;
    for (final int unit in utf8.encode(normUrl)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static String _disambiguateKey(
    String baseKey,
    String normUrl,
    Map<String, String?> occupied,
  ) {
    final String digest = _shortUrlHash(normUrl);
    final String prefix = baseKey.length > 35
        ? baseKey.substring(0, 35)
        : baseKey;
    String candidate = '${prefix}_$digest';
    int seq = 2;
    while (occupied.containsKey(candidate) && occupied[candidate] != normUrl) {
      candidate = '${prefix}_${digest}_$seq';
      seq++;
    }
    occupied[candidate] = normUrl;
    return candidate;
  }

  static SourceAliases _collapseAliases(SourceAliases input) {
    final SourceAliases collapsed = <String, SourceAlias>{};
    for (final MapEntry<String, SourceAlias> entry in input.entries) {
      String target = entry.value.target;
      int maxTime = entry.value.updatedAt;
      final Set<String> seen = <String>{entry.key};
      while (input.containsKey(target) && seen.add(target)) {
        final SourceAlias next = input[target]!;
        if (next.url != entry.value.url) break;
        target = next.target;
        maxTime = max(maxTime, next.updatedAt);
      }
      if (target != entry.key) {
        collapsed[entry.key] = SourceAlias(
          target: target,
          url: entry.value.url,
          updatedAt: maxTime,
        );
      }
    }
    return collapsed;
  }

  static _SideData _remapSide(_SideData side, Map<String, String> remap) {
    if (remap.isEmpty) return side;
    final List<Source> newSources = <Source>[
      for (final Source s in side.sources)
        remap.containsKey(s.sourceKey)
            ? s.copyWith(sourceKey: remap[s.sourceKey]!)
            : s,
    ];
    final List<Favorite> newFavs = <Favorite>[
      for (final Favorite f in side.favorites)
        remap.containsKey(f.sourceKey)
            ? f.copyWith(
                sourceKey: remap[f.sourceKey]!,
                itemKey: '${remap[f.sourceKey]!}:${f.vodId}',
              )
            : f,
    ];
    final List<WatchProgressData> newHistory = <WatchProgressData>[
      for (final WatchProgressData h in side.history)
        remap.containsKey(h.sourceKey)
            ? h.copyWith(
                sourceKey: remap[h.sourceKey]!,
                itemKey: '${remap[h.sourceKey]!}:${h.vodId}',
              )
            : h,
    ];
    final Tombstones newMarks = <String, Map<String, int>>{};
    for (final MapEntry<String, Map<String, int>> group
        in side.tombstones.entries) {
      final Map<String, int> dest = newMarks[group.key] ??= <String, int>{};
      for (final MapEntry<String, int> item in group.value.entries) {
        if (group.key == 'repositories') {
          dest[item.key] = max(dest[item.key] ?? 0, item.value);
        } else if (group.key == 'sources') {
          final String k = remap[item.key] ?? item.key;
          dest[k] = max(dest[k] ?? 0, item.value);
        } else {
          final int colon = item.key.indexOf(':');
          final String sk = colon > 0 ? item.key.substring(0, colon) : '';
          final String? target = remap[sk];
          final String k = target == null
              ? item.key
              : '$target${item.key.substring(colon)}';
          dest[k] = max(dest[k] ?? 0, item.value);
        }
      }
    }
    return _SideData(
      sources: newSources,
      favorites: newFavs,
      history: newHistory,
      tombstones: newMarks,
    );
  }

  static SyncSnapshot merge(
    SyncSnapshot local,
    SyncSnapshot remote, {
    bool preserveLocalSurfaceMode = true,
    int? nowMs,
  }) {
    final a = local.data, b = remote.data;

    // 1. 合并跨轮持久化片源别名（含 URL 绑定，避免误伤同名不同 API 的其他设备片源）
    final SourceAliases persistedAliases = <String, SourceAlias>{};
    for (final SourceAliases map in <SourceAliases>[
      local.sourceAliases,
      remote.sourceAliases,
    ]) {
      for (final MapEntry<String, SourceAlias> entry in map.entries) {
        final SourceAlias? prev = persistedAliases[entry.key];
        if (prev == null ||
            entry.value.updatedAt > prev.updatedAt ||
            (entry.value.updatedAt == prev.updatedAt &&
                entry.value.target.compareTo(prev.target) > 0)) {
          persistedAliases[entry.key] = entry.value;
        }
      }
    }
    final SourceAliases resolvedPersisted = _collapseAliases(persistedAliases);

    _SideData applyPersisted(_SideData side) {
      final Map<String, String> remap = <String, String>{};
      final Set<String> occupied = <String>{
        for (final Source s in side.sources) s.sourceKey,
      };
      for (final Source s in side.sources) {
        final SourceAlias? alias = resolvedPersisted[s.sourceKey];
        if (alias != null &&
            alias.url == _normUrl(s) &&
            !occupied.contains(alias.target)) {
          remap[s.sourceKey] = alias.target;
        }
      }
      return _remapSide(side, remap);
    }

    _SideData sideA = applyPersisted(
      _SideData(
        sources: a.sources,
        favorites: a.favorites,
        history: a.history,
        tombstones: local.tombstones,
      ),
    );
    _SideData sideB = applyPersisted(
      _SideData(
        sources: b.sources,
        favorites: b.favorites,
        history: b.history,
        tombstones: remote.tombstones,
      ),
    );

    // 2. 先解决双端「同 sourceKey、不同规范化 apiUrl」的身份冲突（完全对称，交换输入结果一致）
    final Map<String, Source> mapA = <String, Source>{
      for (final Source s in sideA.sources) s.sourceKey: s,
    };
    final Map<String, Source> mapB = <String, Source>{
      for (final Source s in sideB.sources) s.sourceKey: s,
    };
    final updatedAliases = SourceAliases.of(resolvedPersisted);
    // 无片源的孤立记录和墓碑无法证明身份，保留其键。相同身份的活片源可复用。
    final allOccupiedKeys = <String, String?>{
      for (final f in [...sideA.favorites, ...sideB.favorites])
        f.sourceKey: null,
      for (final h in [...sideA.history, ...sideB.history]) h.sourceKey: null,
      for (final side in [sideA, sideB])
        for (final key in side.tombstones['sources']?.keys ?? const <String>[])
          key: null,
      for (final s in [...sideA.sources, ...sideB.sources])
        s.sourceKey: _normUrl(s),
    };
    final Map<String, String> conflictRemapA = <String, String>{};
    final Map<String, String> conflictRemapB = <String, String>{};
    for (final String key in mapA.keys) {
      final Source? sb = mapB[key];
      if (sb == null) continue;
      final Source sa = mapA[key]!;
      final String urlA = _normUrl(sa);
      final String urlB = _normUrl(sb);
      if (urlA == urlB) continue;
      // 规范化 URL 字典序较小的一方保留原 key，另一方分配确定性不冲突新 key，
      // 同步迁移该方的收藏、历史与墓碑，既不丢片源也不串源。
      final keepA = urlA.compareTo(urlB) < 0;
      final identity = keepA ? urlB : urlA;
      final target = _disambiguateKey(key, identity, allOccupiedKeys);
      (keepA ? conflictRemapB : conflictRemapA)[key] = target;
      updatedAliases[key] = SourceAlias(
        target: target,
        url: identity,
        updatedAt: max(nowMs ?? 0, max(sa.updatedAt, sb.updatedAt)),
      );
    }
    sideA = _remapSide(sideA, conflictRemapA);
    sideB = _remapSide(sideB, conflictRemapB);

    // 3. 合并双端墓碑
    final Tombstones marks = <String, Map<String, int>>{};
    for (final Tombstones t in <Tombstones>[
      sideA.tombstones,
      sideB.tombstones,
    ]) {
      for (final MapEntry<String, Map<String, int>> group in t.entries) {
        final Map<String, int> dest = marks[group.key] ??= <String, int>{};
        for (final MapEntry<String, int> e in group.value.entries) {
          dest[e.key] = max(dest[e.key] ?? 0, e.value);
        }
      }
    }

    // 相同时间固定按序列化内容裁决，消除输入顺序对结果的影响。
    bool wins(int x, int y, Object left, Object right) =>
        x > y || x == y && jsonEncode(left).compareTo(jsonEncode(right)) > 0;

    List<T> rows<T extends Object>(
      String table,
      Iterable<T> input,
      String Function(T) key,
      int Function(T) time,
    ) {
      final result = <String, T>{};
      final deleted = marks[table];
      for (final row in input) {
        final id = key(row);
        if ((deleted?[id] ?? -1) > time(row)) continue;
        deleted?.remove(id);
        final old = result[id];
        if (old == null || wins(time(row), time(old), row, old)) {
          result[id] = row;
        }
      }
      return result.values.toList()..sort((x, y) {
        final cmp = time(y).compareTo(time(x));
        return cmp != 0 ? cmp : key(x).compareTo(key(y));
      });
    }

    // 4. 合并片源，再按规范化 apiUrl 去重不同 sourceKey 别名，并持久化别名供离线设备跨轮同步使用
    final List<Source> mergedByKey = rows<Source>(
      'sources',
      <Source>[...sideA.sources, ...sideB.sources],
      (s) => s.sourceKey,
      (s) => s.updatedAt,
    );
    final Map<String, Source> byUrl = <String, Source>{};
    final Map<String, String> roundAliases = <String, String>{};
    for (final Source s in mergedByKey) {
      final String normUrl = _normUrl(s);
      final Source kept = byUrl.putIfAbsent(normUrl, () => s);
      if (kept != s) {
        roundAliases[s.sourceKey] = kept.sourceKey;
        updatedAliases[s.sourceKey] = SourceAlias(
          target: kept.sourceKey,
          url: normUrl,
          updatedAt: max(nowMs ?? 0, max(kept.updatedAt, s.updatedAt)),
        );
      }
    }
    final SourceAliases finalAliases = _collapseAliases(updatedAliases);
    final List<Source> sorted = byUrl.values.toList()
      ..sort(
        (x, y) => x.priority == y.priority
            ? x.sourceKey.compareTo(y.sourceKey)
            : x.priority.compareTo(y.priority),
      );

    // 删除只保留在规范键上，离线副本由第一步按（旧键、身份）精确映射。
    // 即使本轮没有占用者，也不能给裸旧键写墓碑，另一台离线设备可能已复用它。
    // 目标删除时延长对应别名有效期，使两者同时过期。
    final deletedSources = marks['sources'];
    for (final entry in finalAliases.entries.toList()) {
      final alias = entry.value;
      final deletedAt = deletedSources?[alias.target];
      if (deletedAt != null && deletedAt > alias.updatedAt) {
        finalAliases[entry.key] = SourceAlias(
          target: alias.target,
          url: alias.url,
          updatedAt: deletedAt,
        );
      }
    }

    for (final String table in const <String>['favorites', 'history']) {
      final Map<String, int> group = marks[table] ?? <String, int>{};
      for (final String key in group.keys.toList()) {
        final int colon = key.indexOf(':');
        if (colon <= 0) continue;
        final String sk = key.substring(0, colon);
        final String? target = roundAliases[sk];
        if (target == null) continue;
        final String id = target + key.substring(colon);
        group[id] = max(group[id] ?? 0, group[key]!);
      }
    }

    final List<Favorite> favorites = rows<Favorite>(
      'favorites',
      <Favorite>[...sideA.favorites, ...sideB.favorites].map((Favorite f) {
        final String? target = roundAliases[f.sourceKey];
        return target == null
            ? f
            : f.copyWith(sourceKey: target, itemKey: '$target:${f.vodId}');
      }),
      (f) => f.itemKey,
      (f) => f.updatedAt,
    );
    final List<WatchProgressData> history = rows<WatchProgressData>(
      'history',
      <WatchProgressData>[...sideA.history, ...sideB.history].map((
        WatchProgressData h,
      ) {
        final String? target = roundAliases[h.sourceKey];
        return target == null
            ? h
            : h.copyWith(sourceKey: target, itemKey: '$target:${h.vodId}');
      }),
      (h) => h.itemKey,
      (h) => h.updatedAt,
    );

    final List<RuleRepository> repositories = rows<RuleRepository>(
      'repositories',
      <RuleRepository>[...a.ruleRepositories, ...b.ruleRepositories],
      (RuleRepository r) => r.id,
      (RuleRepository r) => r.updatedAt,
    );

    final theme =
        wins(
          remote.themeUpdatedAt,
          local.themeUpdatedAt,
          LocalBackupCodec.themeJson(b.theme),
          LocalBackupCodec.themeJson(a.theme),
        )
        ? b.theme
        : a.theme;
    final bool remotePlayerWins = wins(
      remote.playerUpdatedAt,
      local.playerUpdatedAt,
      LocalBackupCodec.playerJson(
        b.prefs.copyWith(
          metadataProxyUrl: SyncSnapshot._syncableProxyUrl(
            b.prefs.metadataProxyUrl,
          ),
        ),
      ),
      LocalBackupCodec.playerJson(
        a.prefs.copyWith(
          metadataProxyUrl: SyncSnapshot._syncableProxyUrl(
            a.prefs.metadataProxyUrl,
          ),
        ),
      ),
    );
    final prefs = remotePlayerWins ? b.prefs : a.prefs;
    final String mergedProxyUrl =
        DioFactory.isSyncableRelayUrl(prefs.metadataProxyUrl)
        ? prefs.metadataProxyUrl
        : a.prefs.metadataProxyUrl;

    return SyncSnapshot(
      LocalBackup(
        theme: preserveLocalSurfaceMode
            ? theme.copyWith(surfaceMode: a.theme.surfaceMode)
            : theme,
        prefs: prefs.copyWith(metadataProxyUrl: mergedProxyUrl),
        sources: sorted,
        favorites: favorites,
        history: history,
        ruleRepositories: repositories,
      ),
      themeUpdatedAt: max(local.themeUpdatedAt, remote.themeUpdatedAt),
      playerUpdatedAt: max(local.playerUpdatedAt, remote.playerUpdatedAt),
      tombstones: marks..removeWhere((_, v) => v.isEmpty),
      sourceAliases: finalAliases,
    );
  }
}

class _SideData {
  const _SideData({
    required this.sources,
    required this.favorites,
    required this.history,
    required this.tombstones,
  });

  final List<Source> sources;
  final List<Favorite> favorites;
  final List<WatchProgressData> history;
  final Tombstones tombstones;
}
