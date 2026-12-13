import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

  Future<void> putSetting(String key, String value) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    return into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(key: key, value: value, updatedAt: now),
    );
  }

  // ── Sources 操作 ──

  Future<List<Source>> loadAllSources() {
    return (select(sources)..orderBy(<OrderingTerm Function(Sources)>[
          (Sources t) => OrderingTerm.asc(t.priority),
          (Sources t) => OrderingTerm.asc(t.sourceKey),
        ]))
        .get();
  }

  Future<void> replaceAllSources(List<SourcesCompanion> rows) {
    return transaction(() async {
      await delete(sources).go();
      if (rows.isEmpty) return;
      await batch((Batch b) {
        b.insertAllOnConflictUpdate(sources, rows);
      });
    });
  }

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

  Future<void> upsertFavorite(FavoritesCompanion row) {
    return into(favorites).insertOnConflictUpdate(row);
  }

  Future<void> deleteFavorite(String itemKey) {
    return (delete(
      favorites,
    )..where(($FavoritesTable t) => t.itemKey.equals(itemKey))).go();
  }

  // ── WatchProgress 操作 ──

  Future<List<WatchProgressData>> loadWatchHistory({int limit = 100}) {
    return (select(watchProgress)
          ..orderBy(<OrderingTerm Function($WatchProgressTable)>[
            ($WatchProgressTable t) => OrderingTerm.desc(t.updatedAt),
          ])
          ..limit(limit))
        .get();
  }

  Future<void> upsertWatchProgress(WatchProgressCompanion row) {
    return into(watchProgress).insertOnConflictUpdate(row);
  }

  Future<void> deleteWatchProgress(String itemKey) {
    return (delete(
      watchProgress,
    )..where(($WatchProgressTable t) => t.itemKey.equals(itemKey))).go();
  }

  Future<void> clearWatchHistory() {
    return delete(watchProgress).go();
  }
}
