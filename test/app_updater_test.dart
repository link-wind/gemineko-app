import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/app_version.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/core/update/app_updater.dart';
import 'package:gemineko_app/core/update/update_http.dart';

import 'mock_adapter.dart';

const tag = 'v99.1.10';
const apk = 'GemiNeko-$tag-android-arm64-v8a.apk';
const digest =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

ResponseBody releaseBody({bool hasSum = true}) => jsonBody({
  'tag_name': tag,
  'body': '改进播放体验',
  'assets': [
    {'name': apk, 'browser_download_url': 'https://invalid.example/wrong'},
    if (hasSum) {'name': 'SHA256SUMS.txt'},
  ],
});

void main() {
  test('应用版本名与 pubspec 一致', () {
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(version?[1], kAppVersion);
  });

  test('按数字、预发布标识比较，忽略构建元数据，拒绝异常标签', () {
    expect(compareAppVersions('v0.1.6', '0.1.5'), isPositive);
    expect(compareAppVersions('0.1.10', '0.1.2'), isPositive);
    expect(compareAppVersions('0.2.0-beta.1', '0.2.0'), isNegative);
    expect(compareAppVersions('0.2.0-beta.10', '0.2.0-beta.2'), isPositive);
    expect(compareAppVersions('v1.0.0+2', '1.0.0+1'), 0);
    for (final bad in ['v1', 'v1.2.3/..', '../v1.0.0', '1.2.3?x']) {
      expect(() => compareAppVersions(bad, '1.2.3'), throwsFormatException);
    }
  });

  test('优先按平台和 ABI 精确匹配，未命中只用对应的通用包', () {
    const v7 = 'GemiNeko-$tag-android-armeabi-v7a.apk';
    const universal = 'GemiNeko-$tag-android-universal.apk';
    const setup = 'GemiNeko-$tag-windows-x64-setup.exe';
    const dmg = 'GemiNeko-$tag-macos-universal.dmg';
    const arm = 'GemiNeko-$tag-macos-arm64.dmg';
    const names = {v7, universal, setup, dmg, apk, arm};
    expect(
      selectInstaller(tag, 'android', ['arm64-v8a', 'armeabi-v7a'], names),
      apk,
    );
    expect(selectInstaller(tag, 'android', ['armeabi-v7a'], names), v7);
    expect(selectInstaller(tag, 'android', ['x86'], names), universal);
    expect(
      selectInstaller(tag, 'android', ['arm64-v8a'], {universal}),
      universal,
    );
    expect(selectInstaller(tag, 'windows', [], names), setup);
    expect(selectInstaller(tag, 'macos', ['arm64'], names), dmg);
    expect(selectInstaller(tag, 'macos', ['arm64'], {arm}), arm);
    expect(selectInstaller(tag, 'macos', [], {arm}), isNull);
    expect(selectInstaller(tag, 'ohos', [], names), isNull);
    expect(selectInstaller('v0.0.1', 'windows', [], names), isNull);
  });

  test('镜像基址校验，禁止注入凭据和参数', () {
    expect(normalizeUpdateMirror(''), '');
    expect(
      normalizeUpdateMirror(' HTTPS://Mirror.example:443/api/// '),
      'https://mirror.example/api',
    );
    expect(
      normalizeUpdateMirror('http://localhost:8080'),
      'http://localhost:8080',
    );
    for (final s in [
      'ftp://m.test',
      'https:///a',
      'https://a b',
      'https://a/b%20c',
      'https://a?',
      'https://a#',
      'https://u:p@m.test',
      'https://@m.test',
      'https://a:0',
      'https://a:65536',
      'https://a\\b',
    ]) {
      expect(() => normalizeUpdateMirror(s), throwsFormatException, reason: s);
    }
  });

  test('同一镜像前缀覆盖 API、安装包及允许的存储重定向，拒绝任意跨域与降级', () async {
    const base = 'https://mirror.example/prefix';
    final seen = <String>[];
    final dio = mockDio((r) {
      seen.add(r.uri.toString());
      expect(r.followRedirects, isFalse);
      expect(r.headers.containsKey('Authorization'), isFalse);
      expect(r.headers.containsKey('Cookie'), isFalse);
      if (seen.length == 1) {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': [
              'https://release-assets.githubusercontent.com/file?x=1',
            ],
          },
        );
      }
      return ResponseBody.fromString('ok', 200);
    });
    dio.options.headers = {'Authorization': 'test', 'Cookie': 'test'};
    dio.options.queryParameters = {'secret': 'test'};
    final http = UpdateHttp(dio, base);
    expect(
      http.route(Uri.parse(latestReleaseUrl)).toString(),
      '$base/repos$kAppRepoPath/releases/latest',
    );
    expect(
      await http.text(
        '$kAppRepoUrl/releases/download/$tag/$apk',
        CancelToken(),
      ),
      'ok',
    );
    expect(seen, [
      '$base$kAppRepoPath/releases/download/$tag/$apk',
      '$base/file?x=1',
    ]);
    for (final url in [
      'https://mirror.example/outside',
      'https://redirect.example/file',
      'http://github.com$kAppRepoPath/releases/download/a',
      'https://user@github.com$kAppRepoPath/releases/download/a',
      'https://github.com/other/releases/download/b',
      'https://github.com.evil.example/',
    ]) {
      expect(() => http.route(Uri.parse(url)), throwsFormatException);
    }
  });

  test('重定向循环受限，拒绝超大元数据', () async {
    int calls = 0;
    final http = UpdateHttp(
      mockDio((_) {
        calls++;
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': [latestReleaseUrl],
          },
        );
      }),
      '',
    );
    await expectLater(
      http.text(latestReleaseUrl, CancelToken()),
      throwsFormatException,
    );
    expect(calls, 6);
    final large = UpdateHttp(
      mockDio((_) => ResponseBody.fromBytes(Uint8List(maxJsonBytes + 1), 200)),
      '',
    );
    await expectLater(
      large.text(latestReleaseUrl, CancelToken()),
      throwsFormatException,
    );
  });

  test('同名精确匹配校验清单，支持 CRLF、二进制标记，拒绝重复与伪造后缀', () {
    expect(parseSha256('${digest.toUpperCase()} *$apk\r\n', apk), digest);
    for (final s in [
      '',
      'abc  $apk',
      '$digest  $apk.bak',
      '$digest  $apk\n$digest  $apk',
    ]) {
      expect(() => parseSha256(s, apk), throwsFormatException);
    }
  });

  test('静默检查按 24 小时节流，忽略只针对指定标签，鸿蒙只显示日志和链接', () async {
    const last = 100;
    const next = last + 86400000;
    expect(
      shouldCheckUpdates(enabled: true, lastMs: last, nowMs: next - 1),
      isFalse,
    );
    expect(
      shouldCheckUpdates(enabled: true, lastMs: last, nowMs: next),
      isTrue,
    );
    expect(shouldCheckUpdates(enabled: false, lastMs: 0, nowMs: next), isFalse);
    expect(shouldCheckUpdates(enabled: true, lastMs: 0, nowMs: 100), isTrue);
    final client = AppUpdater(
      mockDio((r) {
        expect(
          r.uri.toString(),
          'https://api.github.com/repos/link-wind/gemineko-app/releases/latest',
        );
        return releaseBody();
      }),
    );
    final result = (await client.check('ohos', [], CancelToken()))!;
    expect(result.canAutoInstall, isFalse);
    expect(result.notes, '改进播放体验');
    expect(result.link, '$kAppRepoUrl/releases/tag/$tag');
    expect(result.shouldNotify(tag), isFalse);
    expect(result.shouldNotify('v1.0.0'), isTrue);
  });

  for (final scenario in [
    '成功',
    '缺少清单',
    '清单返回 404',
    '文件名不匹配',
    '哈希篡改',
    '超限',
    '取消',
    '中途断开',
  ]) {
    test('流式下载和磁盘 SHA-256 校验，$scenario', () async {
      final cache = await Directory.systemTemp.createTemp('gemineko-test-');
      addTearDown(() => cache.delete(recursive: true));
      final token = CancelToken();
      final progress = <int>[];
      final client = AppUpdater(
        mockDio((r) {
          if (r.path == latestReleaseUrl) {
            return releaseBody(hasSum: scenario != '缺少清单');
          }
          if (r.path.endsWith('/SHA256SUMS.txt')) {
            if (scenario == '清单返回 404') return ResponseBody.fromString('', 404);
            return ResponseBody.fromString(
              '$digest  ${scenario == '文件名不匹配' ? 'other.apk' : apk}',
              200,
            );
          }
          expect(r.path, '$kAppRepoUrl/releases/download/$tag/$apk');
          final stream =
              Stream<Uint8List>.fromIterable([
                Uint8List.fromList([97]),
                Uint8List.fromList([98, scenario == '哈希篡改' ? 100 : 99]),
              ]).map((chunk) {
                if (scenario == '中途断开' && chunk.length > 1) {
                  throw const SocketException('断开');
                }
                return chunk;
              });
          return ResponseBody(
            stream,
            200,
            headers: {
              'content-length': [scenario == '超限' ? '209715201' : '3'],
            },
          );
        }),
      );
      final release = (await client.check('android', ['arm64-v8a'], token))!;
      final result = client.download(
        release,
        cache,
        token,
        onProgress: (received, total) {
          expect(total, 3);
          progress.add(received);
          if (scenario == '取消') token.cancel();
        },
      );
      if (scenario == '成功') {
        final verified = await result;
        expect(await verified.file.readAsString(), 'abc');
        expect(progress, [1, 3]);
        expect(verified.file.parent.parent.path, endsWith('updates'));
        await verified.delete();
      } else {
        await expectLater(
          result,
          ['取消', '中途断开'].contains(scenario)
              ? throwsA(anything)
              : throwsFormatException,
        );
      }
      expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
    });
  }
}
