import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/hls/hls_local_proxy.dart';
import 'package:gemineko_app/features/player/playback_url_resolver.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';

class _BrokenProxy extends HlsLocalProxy {
  @override
  Future<void> start() => Future.error(StateError('bind failed'));
}

void main() {
  const url = 'https://video.example.test/v.m3u8?part=1&secret=abc';
  late HlsLocalProxy proxy;
  setUp(() => proxy = HlsLocalProxy());
  tearDown(() => proxy.close());
  Future<PlaybackTarget> resolve({
    String kind = 'hls',
    bool enabled = true,
    bool direct = false,
    String? requestId,
    HlsLocalProxy? service,
  }) => PlaybackUrlResolver.resolve(
    PlayEpisode(
      ordinal: 1,
      title: '一',
      kind: kind,
      url: kind == 'hls' ? url : 'https://video.example.test/v.$kind',
    ),
    hlsAdCleanEnabled: enabled,
    forceDirect: direct,
    proxy: service ?? proxy,
    requestId: requestId,
  );

  test('开启护盾时仅 HLS 懒启动代理并分配不透明回环路径（不泄露上游查询参数）', () async {
    final target = await resolve(requestId: 'req-1');
    expect(target.proxied, isTrue);
    expect(target.requestId, 'req-1');
    expect(target.uri!.host, '127.0.0.1');
    expect(target.uri!.path, matches(RegExp(r'^/p/[0-9a-f]{32}\.m3u8$')));
    expect(target.uri!.queryParameters, isEmpty);
    expect(target.uri.toString(), isNot(contains('secret')));
  });
  test('关闭、强制直连和 MP4 不启动代理', () async {
    expect((await resolve(enabled: false)).uri.toString(), url);
    expect((await resolve(direct: true)).uri.toString(), url);
    expect(
      (await resolve(kind: 'mp4')).uri.toString(),
      'https://video.example.test/v.mp4',
    );
    expect(proxy.isRunning, isFalse);
  });
  test('网页线路即使强制直连仍然阻断', () async {
    final target = await resolve(kind: 'embed', direct: true);
    expect(target.uri, isNull);
    expect(target.message, contains('切换下一线路'));
    expect(target.message, contains('切换其他片源'));
  });
  test('绑定失败降级直连并返回提示', () async {
    final broken = _BrokenProxy();
    addTearDown(broken.close);
    final target = await resolve(service: broken);
    expect(target.uri.toString(), url);
    expect(target.proxied, isFalse);
    expect(target.message, contains('启动失败'));
  });
}
