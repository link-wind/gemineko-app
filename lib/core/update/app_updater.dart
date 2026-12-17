import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

import '../app_version.dart';
import '../network/bounded_http.dart';
import 'update_http.dart';

Version _version(String tag) {
  if (tag.length > 100 || !RegExp(r'^v?[0-9][0-9A-Za-z.+-]*$').hasMatch(tag)) {
    throw const FormatException('更新版本号无效');
  }
  try {
    final v = Version.parse(tag.replaceFirst(RegExp('^v'), ''));
    // 构建元数据不影响语义版本的优先级。
    return Version.parse(v.toString().split('+').first);
  } on FormatException {
    throw const FormatException('更新版本号无效');
  }
}

int compareAppVersions(String a, String b) =>
    _version(a).compareTo(_version(b));

bool shouldCheckUpdates({
  required bool enabled,
  required int lastMs,
  required int nowMs,
}) =>
    enabled &&
    (lastMs <= 0 ||
        lastMs > nowMs ||
        nowMs - lastMs >= const Duration(days: 1).inMilliseconds);

String? selectInstaller(
  String tag,
  String platform,
  List<String> abis,
  Set<String> names,
) {
  final suffixes = switch (platform) {
    'android' => [
      for (final abi in abis)
        if (abi == 'arm64-v8a' || abi == 'armeabi-v7a') 'android-$abi.apk',
      'android-universal.apk',
    ],
    'windows' => ['windows-x64-setup.exe'],
    'macos' => [
      'macos-universal.dmg',
      if (abis.contains('arm64')) 'macos-arm64.dmg',
    ],
    _ => <String>[],
  };
  for (final suffix in suffixes) {
    final name = 'GemiNeko-$tag-$suffix';
    if (names.contains(name)) return name;
  }
  return null;
}

String parseSha256(String sums, String name) {
  final linePattern = RegExp(r'^([a-fA-F0-9]{64})[ \t]+\*?(.+)$');
  String? result;
  for (final line in const LineSplitter().convert(sums)) {
    final match = linePattern.firstMatch(line);
    if (match == null || match[2] != name) continue;
    if (result != null) {
      throw const FormatException('SHA256SUMS.txt 包含重复的安装包校验值');
    }
    result = match[1]!.toLowerCase();
  }
  if (result == null) {
    throw const FormatException('SHA256SUMS.txt 缺少对应安装包的有效 SHA-256');
  }
  return result;
}

final class AppRelease {
  const AppRelease._(
    this.tag,
    this.notes,
    this.installer,
    this.hasChecksums,
    this.platform,
    this.mirror,
  );
  final String tag;
  final String notes;
  final String? installer;
  final bool hasChecksums;
  final String platform;
  final String mirror;
  String get link => '$kAppRepoUrl/releases/tag/$tag';
  bool get canAutoInstall => installer != null;
  bool shouldNotify(String ignoredTag) => tag != ignoredTag;
  // 从经校验的标签和白名单文件名重建同一发布下的直链，拒绝响应中任意外部地址。
  String _url(String name) => '$kAppRepoUrl/releases/download/$tag/$name';
}

final class VerifiedInstaller {
  const VerifiedInstaller._(this.file, this._expected);
  final File file;
  final String _expected;

  // 授权返回后再次安装也必须验证磁盘内容。
  Future<void> verify(CancelToken token) async {
    if (await file.length() > maxInstallerBytes) {
      throw const FormatException('安装包超过 200 MiB');
    }
    final digest = await sha256
        .bind(
          file.openRead().map((bytes) {
            _checkCancelled(token);
            return bytes;
          }),
        )
        .first;
    _checkCancelled(token);
    if (digest.toString() != _expected) {
      throw const FormatException('安装包 SHA-256 校验失败，请重新下载');
    }
  }

  Future<void> delete() async {
    if (await file.parent.exists()) await file.parent.delete(recursive: true);
  }
}

void _checkCancelled(CancelToken token) {
  if (token.isCancelled) throw const NetworkFailure('更新已取消', cancelled: true);
}

class AppUpdater {
  AppUpdater(Dio dio, {String mirrorBaseUrl = ''})
    : _http = UpdateHttp(dio, mirrorBaseUrl);
  final UpdateHttp _http;

  Future<AppRelease?> check(
    String platform,
    List<String> abis,
    CancelToken token,
  ) async {
    final raw = await _http.text(latestReleaseUrl, token);
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('无法解析发布信息，请检查镜像地址');
    }
    if (data is! Map || data['tag_name'] is! String) {
      throw const FormatException('发布信息缺少版本号');
    }
    final tag = data['tag_name'] as String;
    if (compareAppVersions(tag, kAppVersion) <= 0) return null;
    final names = <String>{
      if (data['assets'] is List)
        for (final item in data['assets'])
          if (item is Map && item['name'] is String) item['name'] as String,
    };
    return AppRelease._(
      tag,
      data['body'] is String ? data['body'] : '',
      selectInstaller(tag, platform, abis, names),
      names.contains('SHA256SUMS.txt'),
      platform,
      _http.mirror,
    );
  }

  Future<VerifiedInstaller> download(
    AppRelease release,
    Directory cache,
    CancelToken token, {
    void Function(int received, int? total)? onProgress,
    void Function()? onVerifying,
  }) async {
    final name = release.installer;
    if (name == null) throw const FormatException('没有适用于当前平台的安装包');
    if (!release.hasChecksums) {
      throw const FormatException('此版本缺少 SHA256SUMS.txt，已阻止安装');
    }
    if (release.mirror != _http.mirror) {
      throw const FormatException('镜像已更改，请重新检查更新');
    }
    _checkCancelled(token);
    final String sums;
    try {
      sums = await _http.text(release._url('SHA256SUMS.txt'), token);
    } on NetworkFailure catch (e) {
      if (e.statusCode != 404) rethrow;
      throw const FormatException('此版本缺少 SHA256SUMS.txt，已阻止安装');
    }
    final expected = parseSha256(sums, name);
    _checkCancelled(token);
    final root = await Directory(p.join(cache.path, 'updates'))
        .create(recursive: true);
    final dir = await root.createTemp('release-');
    final package = VerifiedInstaller._(File(p.join(dir.path, name)), expected);
    try {
      final output = await package.file.open(mode: FileMode.write);
      try {
        int received = 0;
        await _http.read(release._url(name), token, (chunk, total) async {
          _checkCancelled(token);
          await output.writeFrom(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }, installer: true);
      } finally {
        await output.close();
      }
      _checkCancelled(token);
      onVerifying?.call();
      await package.verify(token);
      return package;
    } catch (_) {
      await package.delete();
      rethrow;
    }
  }
}
