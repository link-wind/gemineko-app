import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../db/app_database.dart';

class CacheResult<T> {
  const CacheResult({
    required this.data,
    required this.fromCache,
    required this.stale,
  });
  final T data;
  final bool fromCache, stale;
}

class MetaCacheRepository {
  MetaCacheRepository(this.db, {int Function()? clock})
    : _now = clock ?? (() => DateTime.now().millisecondsSinceEpoch);
  final AppDatabase db;
  final int Function() _now;

  Future<CacheResult<T>> getOrFetch<T>({
    required String cacheKey,
    required Duration ttl,
    required Duration staleTtl,
    required Future<String> Function() fetcher,
    required T Function(String) parse,
    bool forceRefresh = false,
  }) async {
    final row = await db.loadMetaCache(cacheKey);
    CacheResult<T>? cached;
    final now = _now();
    if (row != null && now <= row.staleUntil) {
      try {
        final data = parse(row.payloadJson);
        if (!forceRefresh && now <= row.expiresAt) {
          return CacheResult(data: data, fromCache: true, stale: false);
        }
        cached = CacheResult(data: data, fromCache: true, stale: true);
      } on FormatException {
        // 本地损坏的条目不可兜底，重新拉取。
      }
    }
    final String raw;
    try {
      raw = await fetcher();
    } catch (e) {
      final bool transientDio =
          e is DioException &&
          !CancelToken.isCancel(e) &&
          const <DioExceptionType>{
            DioExceptionType.connectionTimeout,
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.connectionError,
          }.contains(e.type);
      final bool offline =
          e is TimeoutException ||
          e is IOException ||
          (e is NetworkFailure && !e.cancelled && e.retryable) ||
          transientDio;
      if (offline && cached != null && _now() <= row!.staleUntil) return cached;
      rethrow;
    }
    final data = parse(raw);
    final fetched = _now();
    await db.upsertMetaCache(
      MetaCacheCompanion.insert(
        cacheKey: cacheKey,
        payloadJson: raw,
        expiresAt: fetched + ttl.inMilliseconds,
        staleUntil: fetched + staleTtl.inMilliseconds,
      ),
    );
    await db.purgeExpiredMetaCache(fetched);
    return CacheResult(data: data, fromCache: false, stale: false);
  }
}
