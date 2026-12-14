import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/core/offline/offline_downloader.dart';
import 'package:gemineko_app/core/offline/offline_media_server.dart';
import 'package:gemineko_app/core/offline/offline_models.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';
import 'package:path/path.dart' as p;

void main() {
  test('MP4 直链下载支持 HTTP 206 Range 断点续传与原子落盘，且超限拒绝', () async {
    final Directory root = await Directory.systemTemp.createTemp(
      'gemineko-offline-mp4',
    );
    addTearDown(() => root.delete(recursive: true));

    final List<int> payload = List<int>.generate(1024, (int i) => i % 251);
    String? receivedRange;
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) async {
      final HttpResponse res = req.response;
      if (req.uri.path == '/movie.mp4') {
        receivedRange = req.headers.value(HttpHeaders.rangeHeader);
        if (receivedRange != null && receivedRange!.startsWith('bytes=')) {
          final int start = int.parse(
            receivedRange!.substring('bytes='.length).split('-').first,
          );
          res.statusCode = HttpStatus.partialContent;
          res.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-${payload.length - 1}/${payload.length}',
          );
          res.headers.contentLength = payload.length - start;
          res.add(payload.sublist(start));
        } else {
          res.statusCode = HttpStatus.ok;
          res.headers.contentLength = payload.length;
          res.add(payload);
        }
      } else {
        res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });

    final Dio dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    final OfflineDownloader downloader = OfflineDownloader(
      dio: dio,
      rootDirProvider: () async => root,
    );

    final String taskId = OfflineEpisodeTask.buildTaskId(
      sourceKey: 's1',
      vodId: '42',
      lineName: '直链',
      episodeOrdinal: 1,
    );
    final String dirName = OfflineEpisodeTask.dirNameForTaskId(taskId);
    final Directory taskDir = await (await downloader.taskDirectory(
      dirName,
    )).create(recursive: true);
    // 预写前 400 字节模拟中断断点
    await File(
      p.join(taskDir.path, 'media.mp4.part'),
    ).writeAsBytes(payload.sublist(0, 400));

    final OfflineEpisodeTask initial = OfflineEpisodeTask(
      taskId: taskId,
      sourceKey: 's1',
      sourceName: '测试源',
      vodId: '42',
      title: '星河',
      lineIndex: 0,
      lineName: '直链',
      episodeOrdinal: 1,
      episodeLabel: '第1集',
      sourceUrl: 'http://127.0.0.1:${server.port}/movie.mp4',
      kind: 'mp4',
      status: OfflineDownloadStatus.queued,
      localDirName: dirName,
      createdAt: 1,
      updatedAt: 1,
    );

    final OfflineEpisodeTask done = await downloader.download(
      initial,
      cancelToken: CancelToken(),
      onProgress: (_) {},
    );
    expect(receivedRange, 'bytes=400-');
    expect(done.isCompleted, isTrue);
    expect(done.entryFileName, 'media.mp4');
    expect(done.downloadedBytes, payload.length);
    final List<int> saved = await File(
      p.join(taskDir.path, 'media.mp4'),
    ).readAsBytes();
    expect(saved, payload);
    expect(await downloader.computeStorageBytes(), payload.length);

    // 超限任务被拒绝
    final OfflineDownloader tinyLimit = OfflineDownloader(
      dio: dio,
      rootDirProvider: () async => root,
      maxTaskBytes: 512,
    );
    final OfflineEpisodeTask over = initial.copyWith(
      status: OfflineDownloadStatus.queued,
    );
    await downloader.deleteTaskFiles(dirName);
    await expectLater(
      tinyLimit.download(
        over,
        cancelToken: CancelToken(),
        onProgress: (_) {},
      ),
      throwsFormatException,
    );
  });

  test('HLS 离线下载自动选最高码率、去广告清洗、本地化 AES-128 密钥并重写相对清单', () async {
    final Directory root = await Directory.systemTemp.createTemp(
      'gemineko-offline-hls',
    );
    addTearDown(() => root.delete(recursive: true));

    final List<String> requestedPaths = <String>[];
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) async {
      requestedPaths.add(req.uri.path);
      final HttpResponse res = req.response;
      switch (req.uri.path) {
        case '/master.m3u8':
          res.write('''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000
high.m3u8
''');
        case '/high.m3u8':
          res.write('''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:5
#EXT-X-KEY:METHOD=AES-128,URI="enc.key"
#EXTINF:5.0,
ads/ad_0.ts
#EXT-X-DISCONTINUITY
#EXTINF:10.0,
main_1.ts
#EXTINF:10.0,
main_2.ts
#EXT-X-ENDLIST
''');
        case '/enc.key':
          res.add(List<int>.filled(16, 7));
        case '/main_1.ts':
          res.add(utf8.encode('TS_SEGMENT_ONE'));
        case '/main_2.ts':
          res.add(utf8.encode('TS_SEGMENT_TWO'));
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });

    final Dio dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    final OfflineDownloader downloader = OfflineDownloader(
      dio: dio,
      rootDirProvider: () async => root,
    );
    final String taskId = OfflineEpisodeTask.buildTaskId(
      sourceKey: 's1',
      vodId: '7',
      lineName: 'HLS',
      episodeOrdinal: 2,
    );
    final OfflineEpisodeTask task = OfflineEpisodeTask(
      taskId: taskId,
      sourceKey: 's1',
      sourceName: '测试源',
      vodId: '7',
      title: '星海',
      lineIndex: 0,
      lineName: 'HLS',
      episodeOrdinal: 2,
      episodeLabel: '第2集',
      sourceUrl: 'http://127.0.0.1:${server.port}/master.m3u8',
      kind: 'hls',
      status: OfflineDownloadStatus.queued,
      localDirName: OfflineEpisodeTask.dirNameForTaskId(taskId),
      createdAt: 1,
      updatedAt: 1,
    );

    final OfflineEpisodeTask done = await downloader.download(
      task,
      cancelToken: CancelToken(),
      onProgress: (_) {},
    );
    expect(done.isCompleted, isTrue);
    expect(done.entryFileName, 'index.m3u8');
    expect(done.totalSegments, 3); // 1 key + 2 main segments（广告被剔除！）
    expect(requestedPaths, isNot(contains('/low.m3u8')));
    expect(requestedPaths, isNot(contains('/ads/ad_0.ts')));

    final Directory dir = await downloader.taskDirectory(done.localDirName);
    final String manifest = await File(p.join(dir.path, 'index.m3u8')).readAsString();
    expect(manifest, contains('URI="key_00000.key"'));
    // 移除首个广告分片导致序列号偏移，应按 RFC 8216 补齐隐式 IV
    expect(manifest, contains('IV=0x00000000000000000000000000000006'));
    expect(manifest, contains('seg_00000.ts'));
    expect(manifest, contains('seg_00001.ts'));
    expect(manifest, isNot(contains('http://')));
  });

  test('OfflineMediaServer 强制令牌校验、防路径穿越与软链逃逸，支持 HTTP 206 Range 拖动', () async {
    final Directory root = await Directory.systemTemp.createTemp(
      'gemineko-offline-srv',
    );
    addTearDown(() => root.delete(recursive: true));
    final Directory epDir = await Directory(
      p.join(root.path, 'ep_safe'),
    ).create(recursive: true);
    final File mediaFile = File(p.join(epDir.path, 'media.mp4'));
    await mediaFile.writeAsBytes(utf8.encode('0123456789ABCDEF'));

    final File secretOutside = File(p.join(root.path, 'outside.txt'));
    await secretOutside.writeAsString('TOP_SECRET');
    final Link evilLink = Link(p.join(epDir.path, 'escape.mp4'));
    await evilLink.create(secretOutside.path);

    final OfflineMediaServer server = OfflineMediaServer();
    await server.start();
    addTearDown(server.close);

    final Uri validUri = server.registerAndBuildUrl(
      localDirName: 'ep_safe',
      taskDirectory: epDir,
      entryFileName: 'media.mp4',
    );

    final HttpClient client = HttpClient();
    addTearDown(client.close);

    // 1. 合法 GET 返回完整字节
    final HttpClientRequest fullReq = await client.getUrl(validUri);
    final HttpClientResponse fullRes = await fullReq.close();
    expect(fullRes.statusCode, HttpStatus.ok);
    expect(await utf8.decoder.bind(fullRes).join(), '0123456789ABCDEF');

    // 2. HTTP Range 返回 206 精确子区间
    final HttpClientRequest rangeReq = await client.getUrl(validUri);
    rangeReq.headers.set(HttpHeaders.rangeHeader, 'bytes=4-9');
    final HttpClientResponse rangeRes = await rangeReq.close();
    expect(rangeRes.statusCode, HttpStatus.partialContent);
    expect(rangeRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes 4-9/16');
    expect(await utf8.decoder.bind(rangeRes).join(), '456789');

    // 3. 越界 Range 返回 416
    final HttpClientRequest badRangeReq = await client.getUrl(validUri);
    badRangeReq.headers.set(HttpHeaders.rangeHeader, 'bytes=99-120');
    final HttpClientResponse badRangeRes = await badRangeReq.close();
    expect(badRangeRes.statusCode, HttpStatus.requestedRangeNotSatisfiable);
    await badRangeRes.drain<void>();

    // 4. 错误令牌返回 403
    final Uri wrongToken = validUri.replace(path: '/offline/wrong/ep_safe/media.mp4');
    final HttpClientResponse forbiddenRes = await (await client.getUrl(wrongToken)).close();
    expect(forbiddenRes.statusCode, HttpStatus.forbidden);
    await forbiddenRes.drain<void>();

    // 5. 软链逃逸沙盒目录返回 403
    final Uri escapeUri = validUri.resolve('escape.mp4');
    final HttpClientResponse escapeRes = await (await client.getUrl(escapeUri)).close();
    expect(escapeRes.statusCode, HttpStatus.forbidden);
    await escapeRes.drain<void>();
  });

  test('本机离线缓存索引严格隔离，不进入 JSON 备份或 WebDAV 远端快照', () async {
    final AppDatabase db = AppDatabase.memory();
    addTearDown(db.close);
    await db.putSetting(
      'offline_downloads_local',
      jsonEncode([
        {'taskId': 'local-only-task', 'sourceKey': 's1'},
      ]),
    );
    final String backupJson = LocalBackupCodec.exportJson(
      await LocalBackup.read(db),
    );
    final String syncJson = (await SyncSnapshot.read(db)).encode();
    expect(backupJson, isNot(contains('offline_downloads_local')));
    expect(backupJson, isNot(contains('local-only-task')));
    expect(syncJson, isNot(contains('offline_downloads_local')));
    expect(syncJson, isNot(contains('local-only-task')));
  });
}
