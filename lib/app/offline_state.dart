/// 剧集沙盒离线下载缓存的 Riverpod 状态管理与并发队列调度。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/media_domain.dart';
import '../core/offline/offline_downloader.dart';
import '../core/offline/offline_media_server.dart';
import '../core/offline/offline_models.dart';
import '../protocols/kazumi/kazumi_client.dart';
import '../protocols/maccms/maccms_client.dart';
import '../protocols/maccms/subscription_parser.dart';
import 'app_state.dart';

export '../core/offline/offline_downloader.dart';
export '../core/offline/offline_media_server.dart';
export '../core/offline/offline_models.dart';

const String kOfflineDownloadsSettingKey = 'offline_downloads_local';

/// 离线沙盒根目录提供者（生产走应用支持目录，测试可覆盖为临时目录）。
final offlineRootDirProvider = Provider<Future<Directory> Function()>(
  (ref) => getApplicationSupportDirectory,
);

/// 进程内仅绑定 127.0.0.1 的离线媒体回环服务（支持 HTTP Range 与本地 HLS）。
final offlineMediaServerProvider = Provider<OfflineMediaServer>((ref) {
  final OfflineMediaServer server = OfflineMediaServer();
  ref.onDispose(() => unawaited(server.close()));
  return server;
});

/// 离线下载器实例（严格复用直连网络客户端，不走元数据代理）。
final offlineDownloaderProvider = Provider<OfflineDownloader>(
  (ref) => OfflineDownloader(
    dio: ref.watch(macCmsClientProvider).transport,
    rootDirProvider: ref.watch(offlineRootDirProvider),
  ),
);

class OfflineDownloadsController extends Notifier<List<OfflineEpisodeTask>> {
  static const int _maxConcurrent = 2;

  final Map<String, CancelToken> _activeTokens = <String, CancelToken>{};
  final Map<String, int> _lastPersistMs = <String, int>{};
  bool _hydrated = false;

  @override
  List<OfflineEpisodeTask> build() {
    ref.onDispose(() {
      for (final CancelToken token in _activeTokens.values) {
        if (!token.isCancelled) token.cancel('disposed');
      }
      _activeTokens.clear();
    });
    if (!_hydrated) {
      _hydrated = true;
      unawaited(_hydrate());
    }
    return const <OfflineEpisodeTask>[];
  }

  Future<void> _hydrate() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final Map<String, String> all = await db.enqueue(db.loadAllSettings);
      if (!ref.mounted) return;
      final String? raw = all[kOfflineDownloadsSettingKey];
      if (raw == null || raw.trim().isEmpty) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final List<OfflineEpisodeTask> loaded = <OfflineEpisodeTask>[];
      bool normalized = false;
      for (final Object? entry in decoded) {
        final OfflineEpisodeTask? task = OfflineEpisodeTask.tryFromJson(entry);
        if (task == null) continue;
        if (task.status == OfflineDownloadStatus.queued ||
            task.status == OfflineDownloadStatus.downloading) {
          loaded.add(task.copyWith(status: OfflineDownloadStatus.paused));
          normalized = true;
        } else {
          loaded.add(task);
        }
      }
      loaded.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      state = List<OfflineEpisodeTask>.unmodifiable(loaded);
      if (normalized) _persist();
    } catch (_) {
      // 忽略损坏的本地缓存索引，保持空列表避免阻塞启动。
    }
  }

  void _persist() {
    if (!ref.mounted) return;
    final String payload = jsonEncode(
      state.map((OfflineEpisodeTask t) => t.toJson()).toList(),
    );
    final db = ref.read(appDatabaseProvider);
    unawaited(
      db
          .enqueue(() => db.putSetting(kOfflineDownloadsSettingKey, payload))
          .catchError((Object _) {}),
    );
  }

  void _upsert(OfflineEpisodeTask task, {bool persistNow = true}) {
    if (!ref.mounted) return;
    final List<OfflineEpisodeTask> next = <OfflineEpisodeTask>[
      task,
      ...state.where((OfflineEpisodeTask t) => t.taskId != task.taskId),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = List<OfflineEpisodeTask>.unmodifiable(next);
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int prev = _lastPersistMs[task.taskId] ?? 0;
    if (persistNow || now - prev >= 800) {
      _lastPersistMs[task.taskId] = now;
      _persist();
    }
  }

  OfflineEpisodeTask? findTask({
    required String sourceKey,
    required String vodId,
    required String lineName,
    required int episodeOrdinal,
  }) {
    final String id = OfflineEpisodeTask.buildTaskId(
      sourceKey: sourceKey,
      vodId: vodId,
      lineName: lineName,
      episodeOrdinal: episodeOrdinal,
    );
    return state.where((OfflineEpisodeTask t) => t.taskId == id).firstOrNull;
  }

  OfflineEpisodeTask? findCompleted({
    required String sourceKey,
    required String vodId,
    required String lineName,
    required int episodeOrdinal,
  }) {
    final OfflineEpisodeTask? task = findTask(
      sourceKey: sourceKey,
      vodId: vodId,
      lineName: lineName,
      episodeOrdinal: episodeOrdinal,
    );
    return task != null && task.isCompleted ? task : null;
  }

  /// 将剧集加入离线缓存队列；返回状态提示文案。
  Future<String> enqueueEpisode({
    required VodDetail detail,
    required int lineIndex,
    required PlayEpisode episode,
    ParsedSourceSite? site,
    MediaDomain? preferredDomain,
  }) async {
    final PlayLine line = detail.playLines[lineIndex];
    final String taskId = OfflineEpisodeTask.buildTaskId(
      sourceKey: detail.sourceKey,
      vodId: detail.vodId,
      lineName: line.name,
      episodeOrdinal: episode.ordinal,
    );
    final OfflineEpisodeTask? existing = state
        .where((OfflineEpisodeTask t) => t.taskId == taskId)
        .firstOrNull;
    if (existing != null) {
      if (existing.isCompleted) return '「${episode.title}」已在本地缓存';
      if (existing.isActive) return '「${episode.title}」正在缓存队列中';
      resume(taskId);
      return '已继续缓存「${episode.title}」';
    }

    String resolvedUrl = episode.url;
    String resolvedKind = episode.kind;
    Map<String, String> headers = const <String, String>{};
    if (site != null && site.isKazumi) {
      headers = site.rule.headers;
      if (resolvedKind == 'embed') {
        try {
          final CancelToken resolveToken = CancelToken();
          resolvedUrl = await ref
              .read(cinemaAggregatorProvider)
              .resolveStream(site, episode.url, resolveToken);
          resolvedKind = KazumiClient.kind(resolvedUrl);
        } catch (e) {
          return MacCmsClient.safeErrorSummary(e);
        }
      }
    }
    if (!const {
      'hls',
      'mp4',
      'mov',
      'webm',
      'mkv',
      'm4v',
    }.contains(resolvedKind)) {
      return '网页嵌入线路暂不支持离线缓存，请切换到直链或 HLS 线路';
    }

    final MediaDomain? explicitDomain = detectExplicitVodDomain(
      isKazumiSource: site?.isKazumi ?? false,
      typeName: detail.typeName,
    );
    final MediaDomain resolvedDomain =
        explicitDomain ??
        (preferredDomain == MediaDomain.anime ||
                preferredDomain == MediaDomain.cinema
            ? preferredDomain!
            : mediaDomainFromChannel(ref.read(activeChannelProvider)) ==
                  MediaDomain.anime
            ? MediaDomain.anime
            : MediaDomain.cinema);
    final Set<String> protectedKeys = <String>{
      for (final OfflineEpisodeTask existingTask in state) existingTask.itemKey,
      detail.itemKey,
    };
    ref
        .read(itemMediaDomainsProvider.notifier)
        .record(
          detail.itemKey,
          resolvedDomain,
          overwrite: explicitDomain != null,
          protectedKeys: protectedKeys,
        );
    final int now = DateTime.now().millisecondsSinceEpoch;
    final OfflineEpisodeTask task = OfflineEpisodeTask(
      taskId: taskId,
      sourceKey: detail.sourceKey,
      sourceName: detail.sourceName,
      vodId: detail.vodId,
      title: detail.title,
      coverUrl: detail.cover,
      lineIndex: lineIndex,
      lineName: line.name,
      episodeOrdinal: episode.ordinal,
      episodeLabel: episode.title,
      sourceUrl: resolvedUrl,
      kind: resolvedKind,
      headers: headers,
      status: OfflineDownloadStatus.queued,
      localDirName: OfflineEpisodeTask.dirNameForTaskId(taskId),
      createdAt: now,
      updatedAt: now,
    );
    _upsert(task);
    _pumpQueue();
    return '已加入缓存队列：${episode.title}';
  }

  void pause(String taskId) {
    final CancelToken? token = _activeTokens.remove(taskId);
    if (token != null && !token.isCancelled) {
      token.cancel('paused');
    }
    final OfflineEpisodeTask? task = state
        .where((OfflineEpisodeTask t) => t.taskId == taskId)
        .firstOrNull;
    if (task == null || task.isCompleted) return;
    _upsert(
      task.copyWith(
        status: OfflineDownloadStatus.paused,
        errorMessage: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _pumpQueue();
  }

  void resume(String taskId) {
    final OfflineEpisodeTask? task = state
        .where((OfflineEpisodeTask t) => t.taskId == taskId)
        .firstOrNull;
    if (task == null || task.isCompleted || task.isActive) return;
    _upsert(
      task.copyWith(
        status: OfflineDownloadStatus.queued,
        errorMessage: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _pumpQueue();
  }

  Future<void> remove(String taskId) async {
    final CancelToken? token = _activeTokens.remove(taskId);
    if (token != null && !token.isCancelled) {
      token.cancel('removed');
    }
    final OfflineEpisodeTask? target = state
        .where((OfflineEpisodeTask t) => t.taskId == taskId)
        .firstOrNull;
    state = List<OfflineEpisodeTask>.unmodifiable(
      state.where((OfflineEpisodeTask t) => t.taskId != taskId),
    );
    _persist();
    if (target != null) {
      await ref
          .read(offlineDownloaderProvider)
          .deleteTaskFiles(target.localDirName);
    }
    _pumpQueue();
  }

  Future<void> clearAll() async {
    for (final CancelToken token in _activeTokens.values) {
      if (!token.isCancelled) token.cancel('cleared');
    }
    _activeTokens.clear();
    state = const <OfflineEpisodeTask>[];
    _persist();
    await ref.read(offlineDownloaderProvider).clearAllFiles();
  }

  /// 检查任务对应的沙盒入口文件是否存在，存在则通过回环离线服务生成可播放 URL。
  Future<Uri?> resolveLocalPlaybackUri(OfflineEpisodeTask task) async {
    if (!task.isCompleted) return null;
    final OfflineDownloader downloader = ref.read(offlineDownloaderProvider);
    final Directory dir = await downloader.taskDirectory(task.localDirName);
    final File entry = File(p.join(dir.path, task.entryFileName));
    if (!entry.existsSync() || entry.lengthSync() <= 0) {
      return null;
    }
    final OfflineMediaServer server = ref.read(offlineMediaServerProvider);
    await server.start();
    return server.registerAndBuildUrl(
      localDirName: task.localDirName,
      taskDirectory: dir,
      entryFileName: task.entryFileName,
    );
  }

  void _pumpQueue() {
    if (!ref.mounted) return;
    while (_activeTokens.length < _maxConcurrent) {
      final OfflineEpisodeTask? next = state
          .where(
            (OfflineEpisodeTask t) =>
                t.status == OfflineDownloadStatus.queued &&
                !_activeTokens.containsKey(t.taskId),
          )
          .lastOrNull;
      if (next == null) break;
      _startTask(next);
    }
  }

  void _startTask(OfflineEpisodeTask task) {
    final CancelToken token = CancelToken();
    _activeTokens[task.taskId] = token;
    final OfflineEpisodeTask running = task.copyWith(
      status: OfflineDownloadStatus.downloading,
      errorMessage: '',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _upsert(running);

    unawaited(() async {
      try {
        final OfflineEpisodeTask done = await ref
            .read(offlineDownloaderProvider)
            .download(
              running,
              cancelToken: token,
              onProgress: (OfflineEpisodeTask updated) {
                if (!ref.mounted ||
                    !identical(_activeTokens[task.taskId], token)) {
                  return;
                }
                _upsert(updated, persistNow: false);
              },
            );
        if (!ref.mounted || !identical(_activeTokens[task.taskId], token)) {
          return;
        }
        _activeTokens.remove(task.taskId);
        _upsert(done);
      } catch (e) {
        if (!ref.mounted || !identical(_activeTokens[task.taskId], token)) {
          return;
        }
        _activeTokens.remove(task.taskId);
        if (e is DioException && CancelToken.isCancel(e)) {
          return;
        }
        final OfflineEpisodeTask? current = state
            .where((OfflineEpisodeTask t) => t.taskId == task.taskId)
            .firstOrNull;
        if (current != null) {
          _upsert(
            current.copyWith(
              status: OfflineDownloadStatus.failed,
              errorMessage: MacCmsClient.safeErrorSummary(e),
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }
      } finally {
        _pumpQueue();
      }
    }());
  }
}

final offlineDownloadsProvider =
    NotifierProvider<OfflineDownloadsController, List<OfflineEpisodeTask>>(
      OfflineDownloadsController.new,
    );
