import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:gemineko_app/core/hls/hls_ad_filter.dart';
import 'package:gemineko_app/core/hls/hls_local_proxy.dart';
import 'package:gemineko_app/core/offline/offline_downloader.dart';
import 'package:gemineko_app/core/offline/offline_media_server.dart';
import 'package:gemineko_app/core/offline/offline_models.dart';
import 'package:path/path.dart' as p;
import 'package:gemineko_app/features/player/playback_engine.dart';
import 'package:gemineko_app/core/anime4k_preset.dart';
import 'package:material_ui/material_ui.dart';

class WidgetProxy extends HlsLocalProxy {
  final StreamController<HlsAdCleanStats> events =
      StreamController<HlsAdCleanStats>.broadcast();
  final StreamController<HlsProxyRejection> rejections =
      StreamController<HlsProxyRejection>.broadcast();
  final Map<String, ({String upstreamUrl, String requestId})> registered =
      <String, ({String upstreamUrl, String requestId})>{};
  int _seq = 0;

  @override
  Stream<HlsAdCleanStats> get statsStream => Stream.multi((sink) {
    final subscription = events.stream.listen(sink.add);
    sink.onCancel = () async {
      unawaited(subscription.cancel());
    };
  });

  @override
  Stream<HlsProxyRejection> get rejectionStream => Stream.multi((sink) {
    final subscription = rejections.stream.listen(sink.add);
    sink.onCancel = () async {
      unawaited(subscription.cancel());
    };
  });

  @override
  Future<void> start() async {}

  @override
  String buildProxyUrl(
    String upstreamM3u8Url, {
    String? requestId,
    Map<String, String> headers = const {},
  }) {
    final String id = (++_seq).toRadixString(16).padLeft(32, '0');
    final String reqId = requestId ?? 'req-$_seq';
    registered[id] = (upstreamUrl: upstreamM3u8Url, requestId: reqId);
    return Uri.http('127.0.0.1:1234', '/p/$id.m3u8').toString();
  }

  String? upstreamFor(Uri? proxyUri) {
    if (proxyUri == null) return null;
    final RegExpMatch? m = RegExp(r'^/p/([0-9a-f]{32})\.m3u8$')
        .firstMatch(proxyUri.path);
    if (m == null) return null;
    return registered[m.group(1)!]?.upstreamUrl;
  }

  String? requestIdFor(Uri? proxyUri) {
    if (proxyUri == null) return null;
    final RegExpMatch? m = RegExp(r'^/p/([0-9a-f]{32})\.m3u8$')
        .firstMatch(proxyUri.path);
    if (m == null) return null;
    return registered[m.group(1)!]?.requestId;
  }

  @override
  Future<void> close() async {
    await events.close();
    await rejections.close();
    await super.close();
  }
}

class WidgetOfflineMediaServer extends OfflineMediaServer {
  final Map<String, String> registered = <String, String>{};

  @override
  Future<void> start() async {}

  @override
  Future<void> close() async {
    registered.clear();
  }

  @override
  Uri registerAndBuildUrl({
    required String localDirName,
    required Directory taskDirectory,
    required String entryFileName,
  }) {
    registered[localDirName] = taskDirectory.absolute.path;
    return Uri.http(
      '127.0.0.1:4321',
      '/offline/testtoken/$localDirName/$entryFileName',
    );
  }
}

/// 在 Widget 测试 FakeAsync 环境中以同步磁盘写入落地真实沙盒文件，避免 IOSink 跨 Zone 阻塞。
class WidgetOfflineDownloader extends OfflineDownloader {
  WidgetOfflineDownloader({
    required super.dio,
    required super.rootDirProvider,
  });

  @override
  Future<OfflineEpisodeTask> download(
    OfflineEpisodeTask task, {
    required CancelToken cancelToken,
    required void Function(OfflineEpisodeTask updated) onProgress,
  }) async {
    final Response<List<int>> res = await dio.get<List<int>>(
      task.sourceUrl,
      cancelToken: cancelToken,
      options: Options(responseType: ResponseType.bytes),
    );
    final List<int> bytes = res.data ?? const <int>[];
    final Directory base = await rootDirProvider();
    final Directory dir = Directory(
      p.join(base.absolute.path, 'offline_cache', task.localDirName),
    )..createSync(recursive: true);
    final File file = File(p.join(dir.path, 'media.mp4'))
      ..writeAsBytesSync(bytes, flush: true);
    final int len = file.lengthSync();
    return task.copyWith(
      status: OfflineDownloadStatus.completed,
      downloadedBytes: len,
      totalBytes: len,
      entryFileName: 'media.mp4',
      errorMessage: '',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<Directory> taskDirectory(String localDirName) async {
    final Directory base = await rootDirProvider();
    return Directory(p.join(base.absolute.path, 'offline_cache', localDirName));
  }

  @override
  Future<void> deleteTaskFiles(String localDirName) async {
    final Directory base = await rootDirProvider();
    final Directory dir = Directory(
      p.join(base.absolute.path, 'offline_cache', localDirName),
    );
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

class FakePlaybackEngine implements PlaybackEngine {
  FakePlaybackEngine({
    this.blockOpen,
    this.blockStop,
    this.blockDispose,
    this.onSetAnime4kPreset,
    this.autoFirstFrame = false,
  });

  final Completer<void>? blockOpen;
  final Completer<void>? blockStop;
  final Completer<void>? blockDispose;
  final Future<void> Function(Anime4kPreset preset)? onSetAnime4kPreset;
  final bool autoFirstFrame;

  final Completer<void> firstFrameCompleter = Completer<void>();
  final playEvents = StreamController<bool>(onCancel: () async {});
  final bufferEvents = StreamController<bool>(onCancel: () async {});
  final positions = StreamController<Duration>(onCancel: () async {});
  final durations = StreamController<Duration>(onCancel: () async {});
  final endings = StreamController<bool>(onCancel: () async {});
  final rates = StreamController<double>(onCancel: () async {});
  final volumes = StreamController<double>(onCancel: () async {});
  final errors = StreamController<String>(onCancel: () async {});
  final shaderErrors = StreamController<String>(onCancel: () async {});
  final calls = <String>[];
  final presets = <Anime4kPreset>[];
  @override
  Future<void> setAnime4kPreset(Anime4kPreset preset) async {
    presets.add(preset);
    if (onSetAnime4kPreset != null) {
      await onSetAnime4kPreset!(preset);
    }
  }

  Uri? url;
  Duration? start;
  bool? openedWithPlay;

  void emitFirstFrame() {
    if (!firstFrameCompleter.isCompleted) {
      firstFrameCompleter.complete();
    }
  }

  @override
  Future<void> get firstFrame => firstFrameCompleter.future;

  @override
  Stream<bool> get playing => playEvents.stream;
  @override
  Stream<bool> get buffering => bufferEvents.stream;
  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => durations.stream;
  @override
  Stream<bool> get completed => endings.stream;
  @override
  Stream<double> get rate => rates.stream;
  @override
  Stream<double> get volume => volumes.stream;
  @override
  Stream<String> get error => errors.stream;
  @override
  Stream<String> get shaderError => shaderErrors.stream;

  Map<String, String>? openedHeaders;

  @override
  Future<void> open(
    Uri uri, {
    Map<String, String>? headers,
    Duration? startPosition,
    bool play = false,
  }) async {
    url = uri;
    openedHeaders = headers;
    start = startPosition;
    openedWithPlay = play;
    calls.add('open');
    if (blockOpen != null) {
      await blockOpen!.future;
    }
    if (positions.isClosed) return;
    positions.add(Duration.zero);
    durations.add(const Duration(minutes: 40));
    if (autoFirstFrame) emitFirstFrame();
  }

  @override
  Future<void> play() async {
    calls.add('play');
    if (!playEvents.isClosed) playEvents.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (!playEvents.isClosed) playEvents.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek ${position.inSeconds}');
    if (!positions.isClosed) positions.add(position);
  }

  @override
  Future<void> setRate(double value) async {
    calls.add('rate $value');
    if (!rates.isClosed) rates.add(value);
  }

  @override
  Future<void> setVolume(double value) async {
    calls.add('volume $value');
    if (!volumes.isClosed) volumes.add(value);
  }

  @override
  Future<void> stop() async {
    calls.add(positions.hasListener ? 'stop before cancel' : 'stop');
    if (blockStop != null) {
      await blockStop!.future;
    }
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    if (blockDispose != null) {
      await blockDispose!.future;
    }
    for (final c in [
      playEvents,
      bufferEvents,
      positions,
      durations,
      endings,
      rates,
      volumes,
      errors,
      shaderErrors,
    ]) {
      unawaited(c.close());
    }
  }

  @override
  Widget buildVideoView(BuildContext context) =>
      const ColoredBox(color: Colors.black);
}
