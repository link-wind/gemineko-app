/// 进程内仅绑定 127.0.0.1 的离线媒体回环服务。
///
/// 通过内存随机 128-bit 令牌和沙盒目录白名单向播放器提供已缓存剧集（支持 HTTP Range
/// 拖动定位与本地 HLS 清单/分片/密钥），从而无需向 libmpv 放开 `file://` 协议。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'offline_models.dart';

class OfflineMediaServer {
  OfflineMediaServer();

  final String _sessionToken = _randomToken();
  final Map<String, String> _registeredDirs = <String, String>{};
  HttpServer? _server;
  Future<void>? _pendingOp;

  bool get isRunning => _server != null;
  int? get port => _server?.port;

  static String _randomToken() {
    final Random rng = Random.secure();
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < 16; i++) {
      out.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }

  Future<void> _serialized(Future<void> Function() action) {
    final Future<void>? prev = _pendingOp;
    final Future<void> next = (prev ?? Future<void>.value()).whenComplete(
      action,
    );
    _pendingOp = next;
    return next.whenComplete(() {
      if (identical(_pendingOp, next)) _pendingOp = null;
    });
  }

  Future<void> start() {
    if (_server != null && _pendingOp == null) return Future<void>.value();
    return _serialized(() async {
      if (_server != null) return;
      final HttpServer server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      server.listen(
        _handle,
        onError: (_) {},
        cancelOnError: false,
      );
      _server = server;
    });
  }

  Future<void> close() {
    if (_server == null && _pendingOp == null) {
      _registeredDirs.clear();
      return Future<void>.value();
    }
    return _serialized(() async {
      final HttpServer? server = _server;
      _server = null;
      _registeredDirs.clear();
      if (server != null) {
        await server.close(force: true);
      }
    });
  }

  /// 注册一个离线任务沙盒目录并生成仅当前进程可访问的回环播放地址。
  Uri registerAndBuildUrl({
    required String localDirName,
    required Directory taskDirectory,
    required String entryFileName,
  }) {
    final HttpServer? server = _server;
    if (server == null) {
      throw StateError('OfflineMediaServer 尚未启动');
    }
    if (!OfflineEpisodeTask.isSafeDirName(localDirName) ||
        !OfflineEpisodeTask.isSafeFileName(entryFileName)) {
      throw const FormatException('离线缓存路径标识非法');
    }
    _registeredDirs[localDirName] = taskDirectory.absolute.path;
    return Uri.http(
      '127.0.0.1:${server.port}',
      '/offline/$_sessionToken/$localDirName/$entryFileName',
    );
  }

  Future<void> _handle(HttpRequest req) async {
    final HttpResponse res = req.response;
    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        await res.close();
        return;
      }
      final List<String> segs = req.uri.pathSegments;
      if (segs.length != 4 ||
          segs[0] != 'offline' ||
          segs[1] != _sessionToken) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }
      final String dirName = segs[2];
      final String fileName = segs[3];
      if (!OfflineEpisodeTask.isSafeDirName(dirName) ||
          !OfflineEpisodeTask.isSafeFileName(fileName)) {
        res.statusCode = HttpStatus.badRequest;
        await res.close();
        return;
      }
      final String? baseDirPath = _registeredDirs[dirName];
      if (baseDirPath == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final Directory baseDir = Directory(baseDirPath);
      if (!await baseDir.exists()) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final File file = File(p.join(baseDir.path, fileName));
      if (!await file.exists()) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      // 校验解析符号链接后的真实路径仍在已注册沙盒目录内，防止软链逃逸。
      final String resolvedBase = await baseDir.resolveSymbolicLinks();
      final String resolvedFile = await file.resolveSymbolicLinks();
      if (!p.isWithin(resolvedBase, resolvedFile)) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }
      final int totalLength = await file.length();
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      res.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      res.headers.set(HttpHeaders.contentTypeHeader, _contentType(fileName));

      final String? rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final ({int start, int end})? parsed = _parseRange(
          rangeHeader,
          totalLength,
        );
        if (parsed == null) {
          res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$totalLength');
          await res.close();
          return;
        }
        final int len = parsed.end - parsed.start + 1;
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${parsed.start}-${parsed.end}/$totalLength',
        );
        res.headers.contentLength = len;
        if (req.method == 'HEAD') {
          await res.close();
          return;
        }
        await res.addStream(file.openRead(parsed.start, parsed.end + 1));
        await res.close();
        return;
      }

      res.statusCode = HttpStatus.ok;
      res.headers.contentLength = totalLength;
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      await res.addStream(file.openRead());
      await res.close();
    } catch (_) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        await res.close();
      } catch (_) {}
    }
  }

  static ({int start, int end})? _parseRange(String header, int totalLength) {
    if (totalLength <= 0) return null;
    final String spec = header.substring('bytes='.length).split(',').first.trim();
    final int dash = spec.indexOf('-');
    if (dash < 0) return null;
    final String left = spec.substring(0, dash).trim();
    final String right = spec.substring(dash + 1).trim();
    if (left.isEmpty) {
      final int? suffix = int.tryParse(right);
      if (suffix == null || suffix <= 0) return null;
      final int start = (totalLength - suffix).clamp(0, totalLength - 1);
      return (start: start, end: totalLength - 1);
    }
    final int? start = int.tryParse(left);
    if (start == null || start < 0 || start >= totalLength) return null;
    final int end;
    if (right.isEmpty) {
      end = totalLength - 1;
    } else {
      final int? parsedEnd = int.tryParse(right);
      if (parsedEnd == null || parsedEnd < start) return null;
      end = parsedEnd >= totalLength ? totalLength - 1 : parsedEnd;
    }
    return (start: start, end: end);
  }

  static String _contentType(String fileName) {
    final String lower = fileName.toLowerCase();
    if (lower.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (lower.endsWith('.ts')) return 'video/mp2t';
    if (lower.endsWith('.mp4') || lower.endsWith('.m4s') || lower.endsWith('.m4v')) {
      return 'video/mp4';
    }
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    return 'application/octet-stream';
  }
}
