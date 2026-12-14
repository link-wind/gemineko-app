import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/anime4k_preset.dart';
export '../../core/anime4k_preset.dart';

class Anime4kShaderManager {
  const Anime4kShaderManager({this.directory});
  final Directory? directory;

  Future<List<String>> prepare(Anime4kPreset preset) async {
    if (preset == Anime4kPreset.off) return const [];
    final base = directory ?? await getApplicationSupportDirectory();
    final dir = await Directory(
      p.join(base.absolute.path, 'shaders', 'anime4k'),
    ).create(recursive: true);
    final paths = <String>[];
    for (final file in preset.files) {
      final bytes = await rootBundle.load('assets/shaders/anime4k/$file');
      final asset = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      final target = File(p.join(dir.path, file));
      if (!await target.exists() ||
          await target.length() != asset.length ||
          !listEquals(await target.readAsBytes(), asset)) {
        final temp = await dir.createTemp();
        try {
          final staged = await File(p.join(temp.path, file))
              .writeAsBytes(asset, flush: true);
          await staged.rename(target.path);
        } finally {
          await temp.delete(recursive: true);
        }
      }
      paths.add(target.path);
    }
    return paths;
  }

  static String joinPaths(List<String> paths, {bool? windows}) {
    final String separator = (windows ?? Platform.isWindows) ? ';' : ':';
    for (final String path in paths) {
      if (path.isEmpty ||
          path.contains(separator) ||
          path.contains('\n') ||
          path.contains('\r') ||
          path.contains('\u0000')) {
        throw const FormatException('着色器路径包含非法分隔符，无法启用超清滤镜');
      }
    }
    return paths.join(separator);
  }
}
