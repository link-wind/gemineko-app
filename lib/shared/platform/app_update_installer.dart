import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/update/app_updater.dart';

class AppUpdateInstaller {
  static const _channel = MethodChannel('com.gemineko/app_updater');

  String get platform => Platform.operatingSystem;

  Future<List<String>> supportedAbis() async {
    if (platform == 'android') {
      return await _channel.invokeListMethod<String>('getSupportedAbis') ?? [];
    }
    if (platform == 'macos' && Abi.current() == Abi.macosArm64) {
      return ['arm64'];
    }
    return [];
  }

  Future<Directory> cacheDirectory() => getTemporaryDirectory();

  Future<String> install(VerifiedInstaller installer) async {
    final path = installer.file.path;
    switch (platform) {
      case 'android':
        final result = await _channel.invokeMethod<String>('installApk', {
          'path': path,
        });
        if (result == 'permissionRequired') {
          return '请在系统设置中允许安装未知应用，返回后再次点击安装。';
        }
        if (result != 'opened') throw const FormatException('无法打开系统安装器');
        return '已打开系统安装器，请按提示安装。';
      case 'windows':
        await Process.start(
          path,
          const <String>[],
          mode: ProcessStartMode.detached,
        );
        exit(0);
      case 'macos':
        await Process.start('open', <String>[
          path,
        ], mode: ProcessStartMode.detached);
        return '请将 GemiNeko.app 拖入「应用程序」，覆盖旧版本。';
      default:
        throw const FormatException('当前平台不支持自动安装');
    }
  }
}
