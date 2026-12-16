import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../protocols/repository/rule_repository.dart';
import '../sync/tombstones.dart';

part 'app_database.g.dart';

/// 应用偏好设置键值表（主题色、基底、去广告、代理分流等）。
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{key};
}

/// 用户导入的外部片源表（零内置源，默认空表）。
class Sources extends Table {
  TextColumn get sourceKey => text()();
  TextColumn get name => text()();
  TextColumn get protocol =>
      text().withDefault(const Constant<String>('maccms'))();
  TextColumn get apiUrl => text()();
  TextColumn get detailUrl => text().withDefault(const Constant<String>(''))();
  TextColumn get rulesJson => text().withDefault(const Constant<String>(''))();
  BoolColumn get isAdult =>
      boolean().withDefault(const Constant<bool>(false))();
  BoolColumn get enabled => boolean().withDefault(const Constant<bool>(true))();
  IntColumn get priority => integer().withDefault(const Constant<int>(100))();
  TextColumn get lastStatus => text().withDefault(const Constant<String>(''))();
  IntColumn get lastLatencyMs => integer().nullable()();
  TextColumn get lastError => text().withDefault(const Constant<String>(''))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{sourceKey};
}

/// 本地收藏表（在看 / 已看）。
class Favorites extends Table {
  TextColumn get itemKey => text()();
  TextColumn get channel =>
      text().withDefault(const Constant<String>('cinema'))();
  TextColumn get sourceKey => text()();
  TextColumn get vodId => text()();
  TextColumn get title => text()();
  TextColumn get coverUrl => text().withDefault(const Constant<String>(''))();
  TextColumn get status =>
      text().withDefault(const Constant<String>('WATCHING'))();
  TextColumn get metaJson => text().withDefault(const Constant<String>('{}'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{itemKey};
}

/// 本地观看进度与历史记录表。
class WatchProgress extends Table {
  TextColumn get itemKey => text()();
  TextColumn get sourceKey => text()();
  TextColumn get vodId => text()();
  TextColumn get title => text()();
  TextColumn get coverUrl => text().withDefault(const Constant<String>(''))();
  IntColumn get lineIndex => integer().withDefault(const Constant<int>(0))();
  IntColumn get episodeOrdinal =>
      integer().withDefault(const Constant<int>(1))();
  TextColumn get episodeLabel =>
      text().withDefault(const Constant<String>(''))();
  IntColumn get positionMs => integer().withDefault(const Constant<int>(0))();
  IntColumn get durationMs => integer().withDefault(const Constant<int>(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{itemKey};
}

/// 元数据与片源接口缓存表（支持 stale-if-error 兜底）。
class MetaCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get payloadJson => text()();
  IntColumn get expiresAt => integer()();
  IntColumn get staleUntil => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{cacheKey};
}

@DriftDatabase(
  tables: <Type>[AppSettings, Sources, Favorites, WatchProgress, MetaCache],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// 内存数据库工厂（用于单元测试与 Widget 测试，毫秒级隔离）。
  factory AppDatabase.memory() => AppDatabase(NativeDatabase.memory());

  /// 真机本地 SQLite 文件工厂（存放在应用沙盒 ApplicationSupport 目录）。
  factory AppDatabase.openLocal() {
    return AppDatabase(
      LazyDatabase(() async {
        final Directory dir = await getApplicationSupportDirectory();
        if (!dir.existsSync()) {
          dir.createSync(recursive: true);
        }
        final File file = File(p.join(dir.path, 'gemineko.sqlite'));
        return NativeDatabase.createInBackground(file);
      }),
    );
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
  );

  /// 串行化本地编辑和备份，确保最后一次操作获胜。失败交给调用方处理，后续写入仍可继续。
  Future<void> _pending = Future.value();
  Future<T> enqueue<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> flush() => _pending;

  // ── AppSettings 操作 ──

  Future<Map<String, String>> loadAllSettings() async {
    final List<AppSetting> rows = await select(appSettings).get();
    return <String, String>{
      for (final AppSetting row in rows) row.key: row.value,
    };
  }

  Future<MetaCacheData?> loadMetaCache(String cacheKey) => (select(
    metaCache,
  )..where((t) => t.cacheKey.equals(cacheKey))).getSingleOrNull();

  Future<void> upsertMetaCache(MetaCacheCompanion row) =>
      into(metaCache).insertOnConflictUpdate(row);

  Future<int> purgeExpiredMetaCache(int nowMs) => (delete(
    metaCache,
  )..where((t) => t.staleUntil.isSmallerThanValue(nowMs))).go();

  Future<Map<String, ({String value, int updatedAt})>>
  loadSettingsWithTimestamp() async => {
    for (final row in await select(appSettings).get())
      row.key: (value: row.value, updatedAt: row.updatedAt),
  };

  Future<void> putSetting(String key, String value, {int? updatedAt}) {
    final int now = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    return into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(key: key, value: value, updatedAt: now),
    );
  }

  Future<Tombstones> loadTombstones() async {
    final row = await (select(
      appSettings,
    )..where((t) => t.key.equals(tombstoneKey))).getSingleOrNull();
    return parseTombstones(
      row?.value ?? '{}',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<SourceAliases> loadSourceAliases() async {
    final row = await (select(
      appSettings,
    )..where((t) => t.key.equals(sourceAliasKey))).getSingleOrNull();
    return parseSourceAliases(
      row?.value ?? '{}',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  // 与实际增删共用事务。同毫秒内删除也必须严格晚于被删行。
  Future<Map<String, int>> trackChanges(
    String table,
    Map<String, int> removed,
    Iterable<String> added,
  ) async {
    final marks = await loadTombstones();
    final group = marks[table] ??= {};
    final now = DateTime.now().millisecondsSinceEpoch;
    final keys = added.toSet();
    final restored = <String, int>{};
    for (final e in removed.entries) {
      if (keys.contains(e.key)) continue;
      group[e.key] = max(now, e.value + 1);
    }
    // 重加旧记录（含手工导入）时，远端可能仍持有相同墓碑。
    for (final key in keys) {
      final deletedAt = group.remove(key);
      if (deletedAt != null) restored[key] = max(now, deletedAt + 1);
    }
    marks.removeWhere((_, v) => v.isEmpty);
    if (removed.isNotEmpty || restored.isNotEmpty) {
      await putSetting(tombstoneKey, jsonEncode(marks));
    }
    return restored;
  }

  /// 持久化用户自配的规则仓库列表（沿用 AppSettings 键，保持 Drift schemaVersion 1），
  /// 并在同一事务中维护删除墓碑以支持 WebDAV 跨端双向同步。
  Future<void> saveRuleRepositories(
    List<RuleRepository> repos, {
    Set<String> unchanged = const <String>{},
  }) {
    return transaction(() async {
      final AppSetting? existingRow = await (select(
        appSettings,
      )..where((t) => t.key.equals(kRuleRepositoriesSettingKey)))
          .getSingleOrNull();
      final Map<String, RuleRepository> oldById = <String, RuleRepository>{
        for (final RuleRepository r
            in RuleRepository.decodeSettings(existingRow?.value))
          r.id: r,
      };
      final Set<String> nextIds = repos.map((RuleRepository r) => r.id).toSet();
      final Map<String, int> restored = await trackChanges(
        'repositories',
        <String, int>{
          for (final RuleRepository r in oldById.values)
            if (!nextIds.contains(r.id)) r.id: r.updatedAt,
        },
        nextIds,
      );
      final List<RuleRepository> persisted = <RuleRepository>[
        for (final RuleRepository r in repos)
          if (unchanged.contains(r.id) && oldById.containsKey(r.id))
            oldById[r.id]!
          else if ((restored[r.id] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: restored[r.id]!)
          else
            r,
      ];
      await putSetting(
        kRuleRepositoriesSettingKey,
        RuleRepository.encodeList(persisted),
      );
    });
  }

  // ── Sources 操作 ──

  Future<List<Source>> loadAllSources() {
    return (select(sources)..orderBy(<OrderingTerm Function(Sources)>[
          (Sources t) => OrderingTerm.asc(t.priority),
          (Sources t) => OrderingTerm.asc(t.sourceKey),
        ]))
        .get();
  }

  Future<void> replaceAllSources(
    List<SourcesCompanion> rows, {
    Set<String> unchanged = const {},
  }) {
    return transaction(() async {
      final old = {for (final s in await loadAllSources()) s.sourceKey: s};
      final keys = rows.map((r) => r.sourceKey.value).toSet();
      final restored = await trackChanges('sources', {
        for (final s in old.values)
          if (!keys.contains(s.sourceKey)) s.sourceKey: s.updatedAt,
      }, keys);
      await delete(sources).go();
      if (rows.isEmpty) return;
      await batch((Batch b) {
        b.insertAllOnConflictUpdate(sources, [
          for (final row in rows)
            if (unchanged.contains(row.sourceKey.value) &&
                old.containsKey(row.sourceKey.value))
              old[row.sourceKey.value]!.toCompanion(false)
            else if ((restored[row.sourceKey.value] ?? -1) >
                row.updatedAt.value)
              row.copyWith(updatedAt: Value(restored[row.sourceKey.value]!))
            else
              row,
        ]);
      });
    });
  }

  /// 仅更新片源测活诊断字段，保留业务 `updated_at`，防止本机测活覆盖远端编辑或复活已删片源。
  Future<void> updateSourceHealth({
    required String sourceKey,
    required String lastStatus,
    required String lastError,
    required int? lastLatencyMs,
  }) => (update(sources)..where((t) => t.sourceKey.equals(sourceKey))).write(
    SourcesCompanion(
      lastStatus: Value(lastStatus),
      lastError: Value(lastError),
      lastLatencyMs: Value(lastLatencyMs),
    ),
  );

  // ── Favorites 操作 ──

  Future<List<Favorite>> loadFavorites({String? status}) {
    final SimpleSelectStatement<$FavoritesTable, Favorite> q = select(
      favorites,
    );
    if (status != null) {
      q.where(($FavoritesTable t) => t.status.equals(status));
    }
    q.orderBy(<OrderingTerm Function($FavoritesTable)>[
      ($FavoritesTable t) => OrderingTerm.desc(t.updatedAt),
    ]);
    return q.get();
  }

  Future<void> upsertFavorite(FavoritesCompanion row) => transaction(() async {
    final restored = await trackChanges('favorites', {}, [row.itemKey.value]);
    final stamp = restored[row.itemKey.value];
    await into(favorites).insertOnConflictUpdate(
      stamp != null && stamp > row.updatedAt.value
          ? row.copyWith(updatedAt: Value(stamp))
          : row,
    );
  });

  Future<void> deleteFavorite(String itemKey) => transaction(() async {
    final deleted = await (delete(
      favorites,
    )..where((t) => t.itemKey.equals(itemKey))).goAndReturn();
    await trackChanges('favorites', {
      for (final row in deleted) row.itemKey: row.updatedAt,
    }, []);
  });

  // ── WatchProgress 操作 ──

  Future<List<WatchProgressData>> loadWatchHistory({int limit = 100}) {
    return (select(watchProgress)
          ..orderBy(<OrderingTerm Function($WatchProgressTable)>[
            ($WatchProgressTable t) => OrderingTerm.desc(t.updatedAt),
          ])
          ..limit(limit))
        .get();
  }

  Future<void> upsertWatchProgress(WatchProgressCompanion row) =>
      transaction(() async {
        final restored = await trackChanges('history', {}, [row.itemKey.value]);
        final stamp = restored[row.itemKey.value];
        await into(watchProgress).insertOnConflictUpdate(
          stamp != null && stamp > row.updatedAt.value
              ? row.copyWith(updatedAt: Value(stamp))
              : row,
        );
      });

  Future<void> deleteWatchProgress(String itemKey) => transaction(() async {
    final deleted = await (delete(
      watchProgress,
    )..where((t) => t.itemKey.equals(itemKey))).goAndReturn();
    await trackChanges('history', {
      for (final row in deleted) row.itemKey: row.updatedAt,
    }, []);
  });

  Future<void> clearWatchHistory() {
    return transaction(() async {
      final rows = await delete(watchProgress).goAndReturn();
      await trackChanges('history', {
        for (final row in rows) row.itemKey: row.updatedAt,
      }, []);
    });
  }
}
