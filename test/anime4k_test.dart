import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/features/player/anime4k_shaders.dart';
import 'package:gemineko_app/features/player/playback_engine.dart';
import 'package:media_kit/media_kit.dart' show PlayerLog;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('真实着色器资源按预设展开、覆盖旧内容、跨平台路径和卸载', () async {
    final dir = await Directory.systemTemp.createTemp('gemineko-shaders');
    addTearDown(() => dir.delete(recursive: true));
    final manager = Anime4kShaderManager(directory: dir);
    final paths = await manager.prepare(Anime4kPreset.modeC);
    expect(paths, hasLength(3));
    for (final path in paths) {
      final shader = await File(path).readAsString();
      expect(shader, contains('//!HOOK MAIN'));
      expect(shader, contains('//!BIND HOOKED'));
      expect(shader, contains('vec4 hook()'));
    }
    final file = File(paths.last);
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(List.filled(bytes.length, 0));
    expect(await manager.prepare(Anime4kPreset.modeA), [paths.last]);
    expect(await file.readAsBytes(), bytes);
    expect(await manager.prepare(Anime4kPreset.modeB), paths.take(2));
    expect(
      Anime4kShaderManager.joinPaths(paths, windows: true),
      paths.join(';'),
    );
    expect(
      Anime4kShaderManager.joinPaths(paths, windows: false),
      paths.join(':'),
    );
    expect(
      Anime4kShaderManager.joinPaths(await manager.prepare(Anime4kPreset.off)),
      isEmpty,
    );
  });

  test('并发解包不损坏着色器文件，且拒绝含平台分隔符或控制字符的路径', () async {
    final dir = await Directory.systemTemp.createTemp('gemineko-shaders-race');
    addTearDown(() => dir.delete(recursive: true));
    final manager = Anime4kShaderManager(directory: dir);
    final results = await Future.wait([
      for (int i = 0; i < 6; i++) manager.prepare(Anime4kPreset.modeC),
    ]);
    for (final paths in results) {
      expect(paths, hasLength(3));
      for (final path in paths) {
        expect(await File(path).readAsString(), contains('vec4 hook()'));
      }
    }
    expect(
      () => Anime4kShaderManager.joinPaths(['/tmp/a:b/x.glsl'], windows: false),
      throwsFormatException,
    );
    expect(
      () =>
          Anime4kShaderManager.joinPaths([r'C:\a;b\x.glsl'], windows: true),
      throwsFormatException,
    );
    expect(
      () => Anime4kShaderManager.joinPaths(['/tmp/bad\n.glsl'], windows: false),
      throwsFormatException,
    );
    expect(
      () => Anime4kShaderManager.joinPaths([''], windows: false),
      throwsFormatException,
    );
  });

  test('MediaKitPlaybackEngine.buildMedia 隔离同 URI 请求头且正确分类着色器日志', () {
    final uri = Uri.parse('https://media.example.test/shared-stream.mp4');
    final withHeaders = MediaKitPlaybackEngine.buildMedia(
      uri,
      headers: const {'Referer': 'https://rules.example.test/'},
    );
    expect(withHeaders.httpHeaders, {'Referer': 'https://rules.example.test/'});

    // 紧接着同一 URI 切换至无头片源时，显式空 Map 阻止 media_kit 从静态缓存复活旧 Referer。
    final withoutHeaders = MediaKitPlaybackEngine.buildMedia(uri);
    expect(withoutHeaders.httpHeaders, isEmpty);
    final emptyHeaders = MediaKitPlaybackEngine.buildMedia(
      uri,
      headers: const {},
    );
    expect(emptyHeaders.httpHeaders, isEmpty);

    expect(
      MediaKitPlaybackEngine.isShaderLogError(
        const PlayerLog(
          prefix: 'vo/gpu',
          level: 'error',
          text: 'Failed to compile user-shader hook',
        ),
      ),
      isTrue,
    );
    expect(
      MediaKitPlaybackEngine.isShaderLogError(
        const PlayerLog(
          prefix: 'vo/gpu',
          level: 'info',
          text: 'Loaded glsl shader ok',
        ),
      ),
      isFalse,
    );
  });
}
