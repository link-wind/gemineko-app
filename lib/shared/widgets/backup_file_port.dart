import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 跨平台（Android / macOS / Windows）JSON 配置文件导入导出接口（便于测试注入）。
abstract class BackupFilePort {
  const BackupFilePort();

  static const int maxImportBytes = 4 * 1024 * 1024;

  /// 将 JSON 文本保存为用户指定的 `.json` 文件；用户取消时返回 `null`。
  Future<String?> saveJsonFile({
    required String fileName,
    required String jsonContent,
  });

  /// 打开系统文件选择器读取 `.json` / `.txt` 配置文件；用户取消时返回 `null`。
  Future<({String name, String content})?> pickJsonFile();
}

class PlatformBackupFilePort extends BackupFilePort {
  const PlatformBackupFilePort();

  @override
  Future<String?> saveJsonFile({
    required String fileName,
    required String jsonContent,
  }) async {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(jsonContent));
    final Uri? saved = await FilePicker.saveFile(
      dialogTitle: '导出 JSON 配置文件',
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
      darwinOptions: const DarwinOptions(saveExtensions: <String>['json']),
      windowsOptions: const WindowsOptions(saveExtensions: <String>['json']),
      linuxOptions: const LinuxOptions(saveExtensions: <String>['json']),
    );
    return saved?.toString();
  }

  @override
  Future<({String name, String content})?> pickJsonFile() async {
    final PlatformFile? file = await FilePicker.pickFile(
      dialogTitle: '选择 JSON 配置文件',
      type: FileType.custom,
      allowedExtensions: const <String>['json', 'txt'],
    );
    if (file == null) return null;

    final int? knownLength = file.lengthSync() ?? await file.length();
    if (knownLength != null && knownLength > BackupFilePort.maxImportBytes) {
      throw const FormatException('配置文件超过 4 MiB 上限');
    }

    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final Uint8List chunk in file.readAsByteStream()) {
      if (builder.length + chunk.length > BackupFilePort.maxImportBytes) {
        throw const FormatException('配置文件超过 4 MiB 上限');
      }
      builder.add(chunk);
    }

    try {
      final String content = utf8.decode(builder.takeBytes());
      return (name: file.name, content: content);
    } on FormatException {
      throw const FormatException('所选文件不是有效的 UTF-8 文本或 JSON');
    }
  }
}

final Provider<BackupFilePort> backupFilePortProvider =
    Provider<BackupFilePort>((_) => const PlatformBackupFilePort());
