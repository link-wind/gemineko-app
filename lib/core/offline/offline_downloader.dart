/// 纯 Dart 剧集沙盒离线下载引擎（支持直链 Range 断点续传与 HLS 去广告分片/密钥本地化）。
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../hls/hls_ad_filter.dart';
import '../network/bounded_http.dart';
import 'offline_models.dart';

class OfflineDownloader {
  OfflineDownloader({
    required this.dio,
    required this.rootDirProvider,
    this.maxTaskBytes = 4 * 1024 * 1024 * 1024,
    this.maxSegmentBytes = 64 * 1024 * 1024,
    this.maxSegments = 5000,
    this.segmentConcurrency = 3,
  });

  final Dio dio;
  final Future<Directory> Function() rootDirProvider;
  final int maxTaskBytes;
  final int maxSegmentBytes;
  final int maxSegments;
  final int segmentConcurrency;

  static const int _maxRedirects = 5;

  static final RegExp _uriAttrRe = RegExp(r'URI="([^"]+)"');
  static final RegExp _bandwidthRe = RegExp(r'BANDWIDTH=(\d+)');

  Future<Directory> cacheRoot() async {
    final Directory base = await rootDirProvider();
    return Directory(
      p.join(base.absolute.path, 'offline_cache'),
    ).create(recursive: true);
  }

  Future<Directory> taskDirectory(String localDirName) async {
    if (!OfflineEpisodeTask.isSafeDirName(localDirName)) {
      throw const FormatException('离线目录标识非法');
    }
    final Directory root = await cacheRoot();
    return Directory(p.join(root.path, localDirName));
  }

  /// 执行单个离线剧集下载任务（支持 HLS 与直链视频、支持断点续传与取消）。
  Future<OfflineEpisodeTask> download(
    OfflineEpisodeTask task, {
    required CancelToken cancelToken,
    required void Function(OfflineEpisodeTask updated) onProgress,
  }) async {
    final Uri? sourceUri = _validateHttpUri(task.sourceUrl);
    if (sourceUri == null) {
      throw const FormatException('仅支持缓存合法的 HTTP(S) 媒体地址');
    }
    final Map<String, String> safeHeaders = _filterHeaders(task.headers);
    final Directory dir = await (await taskDirectory(
      task.localDirName,
    )).create(recursive: true);

    if (task.kind == 'hls') {
      return _downloadHls(
        task,
        sourceUri,
        safeHeaders,
        dir,
        cancelToken,
        onProgress,
      );
    }
    return _downloadDirect(
      task,
      sourceUri,
      safeHeaders,
      dir,
      cancelToken,
      onProgress,
    );
  }

  Future<OfflineEpisodeTask> _downloadDirect(
    OfflineEpisodeTask task,
    Uri initialUri,
    Map<String, String> headers,
    Directory dir,
    CancelToken cancelToken,
    void Function(OfflineEpisodeTask updated) onProgress,
  ) async {
    final String ext = _extensionForKind(task.kind);
    final String entryName = 'media.$ext';
    final File targetFile = File(p.join(dir.path, entryName));
    if (await targetFile.exists() && await targetFile.length() > 0) {
      final int bytes = await targetFile.length();
      return task.copyWith(
        status: OfflineDownloadStatus.completed,
        downloadedBytes: bytes,
        totalBytes: bytes,
        entryFileName: entryName,
        errorMessage: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }

    final File partFile = File(p.join(dir.path, '$entryName.part'));
    int existing = await partFile.exists() ? await partFile.length() : 0;
    if (existing >= maxTaskBytes) {
      await partFile.delete();
      existing = 0;
    }

    final Map<String, String> reqHeaders = <String, String>{
      ...headers,
      if (existing > 0) 'Range': 'bytes=$existing-',
    };
    final _StreamFetch fetched = await _openStreamWithRedirects(
      initialUri,
      headers: reqHeaders,
      cancelToken: cancelToken,
    );
    try {
      final int status = fetched.statusCode;
      if (status != 200 && status != 206) {
        if (status == 416 && existing > 0) {
          await partFile.delete();
          throw const NetworkFailure('断点位置已失效，请重试重新下载', statusCode: 416);
        }
        throw NetworkFailure('下载失败（HTTP $status）', statusCode: status);
      }
      final bool append = status == 206 && existing > 0;
      int downloaded = append ? existing : 0;
      int totalBytes = 0;
      if (append) {
        final String? contentRange = fetched.headers.value('content-range');
        final RegExpMatch? m = contentRange == null
            ? null
            : RegExp(r'/(\d+)$').firstMatch(contentRange);
        totalBytes = m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
      } else {
        totalBytes =
            int.tryParse(fetched.headers.value('content-length') ?? '') ?? 0;
      }
      if (totalBytes > maxTaskBytes) {
        throw const FormatException('媒体文件超过 4 GiB 缓存上限');
      }

      final IOSink sink = partFile.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      int lastReportedAt = 0;
      try {
        await for (final List<int> chunk in fetched.stream) {
          if (cancelToken.isCancelled) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: fetched.finalUri.toString()),
              reason: 'cancelled',
            );
          }
          downloaded += chunk.length;
          if (downloaded > maxTaskBytes) {
            throw const FormatException('媒体文件超过 4 GiB 缓存上限');
          }
          sink.add(chunk);
          final int now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastReportedAt >= 200) {
            lastReportedAt = now;
            onProgress(
              task.copyWith(
                status: OfflineDownloadStatus.downloading,
                downloadedBytes: downloaded,
                totalBytes: totalBytes,
                errorMessage: '',
                updatedAt: now,
              ),
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (downloaded <= 0) {
        throw const FormatException('下载内容为空');
      }
      await partFile.rename(targetFile.path);
      return task.copyWith(
        status: OfflineDownloadStatus.completed,
        downloadedBytes: downloaded,
        totalBytes: totalBytes > 0 ? totalBytes : downloaded,
        entryFileName: entryName,
        errorMessage: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    } finally {
      fetched.close();
    }
  }

  Future<OfflineEpisodeTask> _downloadHls(
    OfflineEpisodeTask task,
    Uri initialUri,
    Map<String, String> headers,
    Directory dir,
    CancelToken cancelToken,
    void Function(OfflineEpisodeTask updated) onProgress,
  ) async {
    ({String body, Uri finalUri}) playlist = await _fetchTextWithRedirects(
      initialUri,
      headers: headers,
      cancelToken: cancelToken,
    );
    if (!playlist.body.contains('#EXTM3U')) {
      throw const FormatException('上游返回的不是有效的 HLS M3U8 清单');
    }

    // 若为主播放列表，自动选择最高带宽变体子清单进行本地化缓存。
    if (playlist.body.contains('#EXT-X-STREAM-INF')) {
      final Uri? variant = _selectBestVariant(playlist.body, playlist.finalUri);
      if (variant == null) {
        throw const FormatException('HLS 主清单缺少可下载的子清单地址');
      }
      playlist = await _fetchTextWithRedirects(
        variant,
        headers: headers,
        cancelToken: cancelToken,
      );
      if (!playlist.body.contains('#EXTM3U')) {
        throw const FormatException('HLS 子清单格式无效');
      }
    }

    // 复用既有去广告清洗器（自动保留 40% 护栏与 AES-128 隐式 IV 修复，且绝对化全部 URI）。
    final HlsAdCleanResult cleaned = cleanHlsPlaylist(
      playlist.body,
      playlist.finalUri.toString(),
      rewriteRelativeUris: true,
    );

    final List<String> lines = cleaned.playlist.split('\n');
    final Map<String, String> assetMap = <String, String>{};
    final List<({Uri uri, String fileName})> downloads =
        <({Uri uri, String fileName})>[];
    int keySeq = 0;
    int initSeq = 0;
    int segSeq = 0;

    String registerAsset(String rawUrl, String prefix, String defaultExt) {
      final String trimmed = rawUrl.trim();
      final String? existing = assetMap[trimmed];
      if (existing != null) return existing;
      final Uri? resolved = _validateHttpUri(trimmed, base: playlist.finalUri);
      if (resolved == null) {
        throw const FormatException('HLS 清单包含非法的非 HTTP(S) 资源地址');
      }
      final int idx = switch (prefix) {
        'key' => keySeq++,
        'init' => initSeq++,
        _ => segSeq++,
      };
      if (segSeq > maxSegments) {
        throw FormatException('HLS 分片数量超过上限（$maxSegments）');
      }
      final String ext = _safeMediaExt(resolved.path, defaultExt);
      final String fileName =
          '${prefix}_${idx.toString().padLeft(5, '0')}.$ext';
      assetMap[trimmed] = fileName;
      downloads.add((uri: resolved, fileName: fileName));
      return fileName;
    }

    final List<String> rewritten = <String>[];
    for (final String rawLine in lines) {
      final String trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#')) {
        if (trimmed.startsWith('#EXT-X-KEY') ||
            trimmed.startsWith('#EXT-X-MAP')) {
          final String prefix = trimmed.startsWith('#EXT-X-KEY')
              ? 'key'
              : 'init';
          final String defaultExt = prefix == 'key' ? 'bin' : 'mp4';
          final String updated = rawLine.replaceAllMapped(_uriAttrRe, (m) {
            final String localName = registerAsset(
              m.group(1)!,
              prefix,
              defaultExt,
            );
            return 'URI="$localName"';
          });
          rewritten.add(updated);
        } else {
          rewritten.add(rawLine);
        }
      } else {
        rewritten.add(registerAsset(trimmed, 'seg', 'ts'));
      }
    }

    if (downloads.isEmpty) {
      throw const FormatException('HLS 清单中未找到可下载的媒体分片');
    }

    int completedCount = 0;
    int totalDownloadedBytes = 0;
    final List<({Uri uri, String fileName})> pending =
        <({Uri uri, String fileName})>[];

    for (final item in downloads) {
      final File f = File(p.join(dir.path, item.fileName));
      if (await f.exists()) {
        final int len = await f.length();
        if (len > 0) {
          completedCount++;
          totalDownloadedBytes += len;
          continue;
        }
      }
      pending.add(item);
    }

    onProgress(
      task.copyWith(
        status: OfflineDownloadStatus.downloading,
        downloadedBytes: totalDownloadedBytes,
        completedSegments: completedCount,
        totalSegments: downloads.length,
        errorMessage: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    int cursor = 0;
    Object? firstError;
    final CancelToken groupCancel = CancelToken();
    cancelToken.whenCancel.then((_) {
      if (!groupCancel.isCancelled) groupCancel.cancel('parent cancelled');
    });

    Future<void> worker() async {
      while (true) {
        if (firstError != null ||
            cancelToken.isCancelled ||
            groupCancel.isCancelled) {
          return;
        }
        if (cursor >= pending.length) return;
        final item = pending[cursor++];
        try {
          final int written = await _downloadSingleFile(
            item.uri,
            File(p.join(dir.path, item.fileName)),
            headers: headers,
            maxBytes: maxSegmentBytes,
            cancelToken: groupCancel,
          );
          totalDownloadedBytes += written;
          if (totalDownloadedBytes > maxTaskBytes) {
            throw const FormatException('HLS 缓存总大小超过 4 GiB 上限');
          }
          completedCount++;
          onProgress(
            task.copyWith(
              status: OfflineDownloadStatus.downloading,
              downloadedBytes: totalDownloadedBytes,
              completedSegments: completedCount,
              totalSegments: downloads.length,
              errorMessage: '',
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        } catch (e) {
          firstError ??= e;
          if (!groupCancel.isCancelled) groupCancel.cancel('sibling failed');
          return;
        }
      }
    }

    final int workers = segmentConcurrency.clamp(1, 6);
    await Future.wait(<Future<void>>[for (int i = 0; i < workers; i++) worker()]);

    if (cancelToken.isCancelled) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: initialUri.toString()),
        reason: 'cancelled',
      );
    }
    if (firstError != null) throw firstError!;

    final File tmpManifest = File(p.join(dir.path, 'index.m3u8.tmp'));
    final File finalManifest = File(p.join(dir.path, 'index.m3u8'));
    await tmpManifest.writeAsString('${rewritten.join('\n')}\n', flush: true);
    await tmpManifest.rename(finalManifest.path);

    return task.copyWith(
      status: OfflineDownloadStatus.completed,
      downloadedBytes: totalDownloadedBytes,
      totalBytes: totalDownloadedBytes,
      completedSegments: downloads.length,
      totalSegments: downloads.length,
      entryFileName: 'index.m3u8',
      errorMessage: '',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<int> _downloadSingleFile(
    Uri uri,
    File target, {
    required Map<String, String> headers,
    required int maxBytes,
    required CancelToken cancelToken,
  }) async {
    final _StreamFetch fetched = await _openStreamWithRedirects(
      uri,
      headers: headers,
      cancelToken: cancelToken,
    );
    try {
      if (fetched.statusCode != 200) {
        throw NetworkFailure(
          '分片下载失败（HTTP ${fetched.statusCode}）',
          statusCode: fetched.statusCode,
        );
      }
      final File part = File('${target.path}.part');
      final IOSink sink = part.openWrite();
      int bytes = 0;
      try {
        await for (final List<int> chunk in fetched.stream) {
          if (cancelToken.isCancelled) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: uri.toString()),
              reason: 'cancelled',
            );
          }
          bytes += chunk.length;
          if (bytes > maxBytes) {
            throw const FormatException('单个分片超过体积上限');
          }
          sink.add(chunk);
        }
        await sink.flush();
      } catch (_) {
        await sink.close();
        if (await part.exists()) {
          await part.delete();
        }
        rethrow;
      }
      await sink.close();
      if (bytes <= 0) {
        if (await part.exists()) await part.delete();
        throw const FormatException('分片响应为空');
      }
      await part.rename(target.path);
      return bytes;
    } finally {
      fetched.close();
    }
  }

  Future<({String body, Uri finalUri})> _fetchTextWithRedirects(
    Uri startUri, {
    required Map<String, String> headers,
    required CancelToken cancelToken,
  }) async {
    Uri current = startUri;
    for (int hop = 0; hop <= _maxRedirects; hop++) {
      String? location;
      final BoundedResponse res = await boundedRequest(
        dio,
        current.toString(),
        headers: headers,
        cancelToken: cancelToken,
        onRedirect: (String? loc) => location = loc,
      );
      if (res.status == 200) {
        return (body: res.body, finalUri: current);
      }
      if (const {301, 302, 303, 307, 308}.contains(res.status)) {
        if (hop >= _maxRedirects || location == null) {
          throw const NetworkFailure('清单重定向次数过多');
        }
        final Uri? next = _validateHttpUri(location!, base: current);
        if (next == null) {
          throw const FormatException('清单重定向至非法地址');
        }
        current = next;
        continue;
      }
      throw NetworkFailure('清单请求失败（HTTP ${res.status}）', statusCode: res.status);
    }
    throw const NetworkFailure('清单重定向次数过多');
  }

  Future<_StreamFetch> _openStreamWithRedirects(
    Uri startUri, {
    required Map<String, String> headers,
    required CancelToken cancelToken,
  }) async {
    Uri current = startUri;
    for (int hop = 0; hop <= _maxRedirects; hop++) {
      final CancelToken hopCancel = CancelToken();
      cancelToken.whenCancel.then((_) {
        if (!hopCancel.isCancelled) hopCancel.cancel('parent cancelled');
      });
      final Response<ResponseBody> response;
      try {
        response = await dio.get<ResponseBody>(
          current.toString(),
          cancelToken: hopCancel,
          options: Options(
            headers: headers.isEmpty ? null : headers,
            responseType: ResponseType.stream,
            followRedirects: false,
            validateStatus: (_) => true,
          ),
        );
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        throw NetworkFailure(
          e.type == DioExceptionType.connectionTimeout ||
                  e.type == DioExceptionType.receiveTimeout
              ? '下载超时，请稍后重试'
              : '网络连接异常，请检查网络',
          retryable: true,
        );
      }
      final int status = response.statusCode ?? 0;
      if (const {301, 302, 303, 307, 308}.contains(status)) {
        final String? loc = response.headers.value('location');
        hopCancel.cancel('redirect');
        final Stream<List<int>>? s = response.data?.stream;
        if (s != null) {
          unawaited(s.listen(null, onError: (_) {}).cancel());
        }
        if (hop >= _maxRedirects || loc == null) {
          throw const NetworkFailure('媒体重定向次数过多');
        }
        final Uri? next = _validateHttpUri(loc, base: current);
        if (next == null) {
          throw const FormatException('媒体重定向至非法地址');
        }
        current = next;
        continue;
      }
      return _StreamFetch(
        statusCode: status,
        headers: response.headers,
        stream: response.data!.stream,
        finalUri: current,
        cancelToken: hopCancel,
      );
    }
    throw const NetworkFailure('媒体重定向次数过多');
  }

  Uri? _selectBestVariant(String master, Uri baseUri) {
    final List<String> lines = master.split('\n');
    int bestBandwidth = -1;
    Uri? bestUri;
    int? pendingBandwidth;
    for (final String raw in lines) {
      final String line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-STREAM-INF')) {
        final RegExpMatch? m = _bandwidthRe.firstMatch(line);
        pendingBandwidth = m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
        continue;
      }
      if (line.startsWith('#')) continue;
      if (pendingBandwidth != null) {
        final Uri? candidate = _validateHttpUri(line, base: baseUri);
        if (candidate != null && pendingBandwidth > bestBandwidth) {
          bestBandwidth = pendingBandwidth;
          bestUri = candidate;
        }
        pendingBandwidth = null;
      }
    }
    return bestUri;
  }

  Future<void> deleteTaskFiles(String localDirName) async {
    if (!OfflineEpisodeTask.isSafeDirName(localDirName)) return;
    final Directory dir = await taskDirectory(localDirName);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<void> clearAllFiles() async {
    final Directory root = await cacheRoot();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  }

  Future<int> computeStorageBytes() async {
    final Directory root = await cacheRoot();
    if (!await root.exists()) return 0;
    int total = 0;
    await for (final FileSystemEntity entity in root.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  static Uri? _validateHttpUri(String raw, {Uri? base}) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty || RegExp(r'[\s\\]').hasMatch(trimmed)) return null;
    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final Uri resolved = base == null ? parsed : base.resolveUri(parsed);
    if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty ||
        resolved.userInfo.isNotEmpty ||
        resolved.port < 1 ||
        resolved.port > 65535) {
      return null;
    }
    return resolved;
  }

  static Map<String, String> _filterHeaders(Map<String, String> input) {
    final Map<String, String> out = <String, String>{};
    for (final MapEntry<String, String> entry in input.entries) {
      final String k = entry.key.trim().toLowerCase();
      final String v = entry.value.trim();
      if ((k == 'user-agent' || k == 'referer') &&
          v.isNotEmpty &&
          !RegExp(r'[\r\n]').hasMatch(v)) {
        out[k == 'user-agent' ? 'User-Agent' : 'Referer'] = v;
      }
    }
    return out;
  }

  static String _extensionForKind(String kind) => switch (kind) {
    'mp4' || 'm4v' => 'mp4',
    'mkv' => 'mkv',
    'webm' => 'webm',
    'mov' => 'mov',
    _ => 'mp4',
  };

  static String _safeMediaExt(String path, String fallback) {
    final String ext = p.extension(path).replaceFirst('.', '').toLowerCase();
    if (const {'ts', 'm4s', 'mp4', 'aac', 'key', 'bin', 'webm', 'm4a'}
        .contains(ext)) {
      return ext;
    }
    return fallback;
  }
}

class _StreamFetch {
  _StreamFetch({
    required this.statusCode,
    required this.headers,
    required this.stream,
    required this.finalUri,
    required this.cancelToken,
  });

  final int statusCode;
  final Headers headers;
  final Stream<List<int>> stream;
  final Uri finalUri;
  final CancelToken cancelToken;

  void close() {
    if (!cancelToken.isCancelled) cancelToken.cancel('done');
  }
}
