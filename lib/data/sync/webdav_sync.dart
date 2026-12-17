import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../db/app_database.dart';
import 'sync_merger.dart';

export 'sync_merger.dart';

class LocalSecrets {
  const LocalSecrets({
    this.tmdbApiKey = '',
    this.webDavPassword = '',
    this.relayToken = '',
  });
  final String tmdbApiKey, webDavPassword, relayToken;

  static Future<LocalSecrets> read(AppDatabase db) async {
    final map = jsonDecode(
      (await db.loadAllSettings())['secrets_local'] ?? '{}',
    );
    return LocalSecrets(
      tmdbApiKey: map['tmdbApiKey'] ?? '',
      webDavPassword: map['webDavPassword'] ?? '',
      relayToken: map['relayToken'] ?? '',
    );
  }

  static Future<void> update(
    AppDatabase db, {
    String? tmdbApiKey,
    String? webDavPassword,
    String? relayToken,
  }) async {
    final old = await read(db);
    await db.putSetting(
      'secrets_local',
      jsonEncode({
        'tmdbApiKey': tmdbApiKey ?? old.tmdbApiKey,
        'webDavPassword': webDavPassword ?? old.webDavPassword,
        'relayToken': relayToken ?? old.relayToken,
      }),
    );
  }
}

/// 原子读取的 WebDAV 配置与密码一致快照（保证服务器地址与密码来自同一版本，绝不跨服错发密码）。
class WebDavCredentials {
  const WebDavCredentials({required this.settings, required this.password});
  final WebDavSettings settings;
  final String password;
}

class WebDavSettings {
  const WebDavSettings({
    this.serverUrl = '',
    this.username = '',
    this.remoteDir = '/GemiNeko',
    this.preserveLocalSurfaceMode = true,
    this.lastSyncAt,
    this.lastSyncMessage = '',
  });
  final String serverUrl, username, remoteDir, lastSyncMessage;
  final bool preserveLocalSurfaceMode;
  final int? lastSyncAt;

  bool sameTarget(WebDavSettings other) =>
      serverUrl == other.serverUrl &&
      username == other.username &&
      remoteDir == other.remoteDir;

  static WebDavSettings _fromJson(Map<String, dynamic> m) => WebDavSettings(
    serverUrl: m['serverUrl'] ?? '',
    username: m['username'] ?? '',
    remoteDir: m['remoteDir'] ?? '/GemiNeko',
    preserveLocalSurfaceMode: m['preserveLocalSurfaceMode'] ?? true,
    lastSyncAt: m['lastSyncAt'],
    lastSyncMessage: m['lastSyncMessage'] ?? '',
  );

  static Future<WebDavSettings> read(AppDatabase db) async {
    final m =
        jsonDecode((await db.loadAllSettings())['webdav_local'] ?? '{}')
            as Map<String, dynamic>;
    return _fromJson(m);
  }

  /// 在单次数据库读取中原子获取 WebDAV 配置与密码，防止配置切换刷新期间发生旧地址+新密码错配。
  static Future<WebDavCredentials> readWithPassword(AppDatabase db) async {
    final all = await db.loadAllSettings();
    final davMap =
        jsonDecode(all['webdav_local'] ?? '{}') as Map<String, dynamic>;
    final secMap =
        jsonDecode(all['secrets_local'] ?? '{}') as Map<String, dynamic>;
    return WebDavCredentials(
      settings: _fromJson(davMap),
      password: secMap['webDavPassword'] ?? '',
    );
  }

  /// 在同一事务中移除 WebDAV 配置与 WebDAV 密码，严格保留本机 TMDB 凭据。
  static Future<void> clearAll(AppDatabase db) => db.transaction(() async {
    await const WebDavSettings().save(db);
    await LocalSecrets.update(db, webDavPassword: '');
  });

  Future<void> save(AppDatabase db, {String? result}) => db.putSetting(
    'webdav_local',
    jsonEncode({
      'serverUrl': serverUrl,
      'username': username,
      'remoteDir': remoteDir,
      'preserveLocalSurfaceMode': preserveLocalSurfaceMode,
      'lastSyncAt': result == null
          ? lastSyncAt
          : DateTime.now().millisecondsSinceEpoch,
      'lastSyncMessage': result ?? lastSyncMessage,
    }),
  );

  /// 仅当数据库当前配置仍指向同一服务器/账号/目录时更新最近同步结果，避免旧任务覆盖用户已切换的新配置。
  Future<void> saveSyncResultIfCurrent(AppDatabase db, String result) =>
      db.transaction(() async {
        final WebDavSettings latest = await read(db);
        if (!latest.sameTarget(this)) return;
        await latest.save(db, result: result);
      });

  Uri get base {
    final uri = Uri.tryParse(serverUrl);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        RegExp(r'[\s\\]').hasMatch(serverUrl) ||
        RegExp(r'^[^:]+://[^/]*@').hasMatch(serverUrl) ||
        username.contains(':')) {
      throw const FormatException('请输入不含账号、密码或查询参数的 HTTP(S) 服务器地址，用户名不能含冒号');
    }
    _segments(serverUrl.substring(serverUrl.indexOf('://') + 3));
    return uri.replace(
      pathSegments: [...uri.pathSegments.where((s) => s.isNotEmpty), ''],
    );
  }

  List<String> get directories => _segments(remoteDir);

  void validate() {
    base;
    directories;
  }

  static List<String> _segments(String path) {
    final result = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      final String decoded;
      if (part.contains('%')) {
        try {
          decoded = Uri.decodeComponent(part);
        } catch (_) {
          throw const FormatException('目录编码无效');
        }
      } else {
        decoded = part;
      }
      if (decoded == '..' ||
          decoded == '.' ||
          RegExp(r'[%/\\?#\x00-\x1f]').hasMatch(decoded)) {
        throw const FormatException('目录不能包含上级路径或非法字符');
      }
      result.add(decoded);
    }
    return result;
  }
}

class WebDavClient {
  WebDavClient({
    required this.dio,
    required this.settings,
    required String password,
  }) : _authorization =
           'Basic ${base64Encode(utf8.encode('${settings.username}:$password'))}';
  final Dio dio;
  final WebDavSettings settings;
  final String _authorization;

  Future<BoundedResponse> _request(
    String method,
    Uri uri,
    Set<int> accepted, {
    String? body,
    BoundedResponse? previous,
  }) async {
    final response = await boundedRequest(
      dio,
      uri.toString(),
      method: method,
      data: body,
      headers: {
        'Authorization': _authorization,
        if (previous?.status == 404) 'If-None-Match': '*',
        if (previous?.etag case final String tag
            when tag.startsWith('"') && tag.endsWith('"'))
          'If-Match': tag,
        if (method == 'PROPFIND') 'Depth': '0',
        if (method == 'PUT') 'Content-Type': 'application/json; charset=utf-8',
      },
      accepted: method == 'GET' ? const {200} : const {},
    );
    if (!accepted.contains(response.status)) {
      final bool retryable =
          response.status == 408 ||
          response.status == 429 ||
          response.status >= 500;
      throw NetworkFailure(
        switch (response.status) {
          401 => '账号或密码错误（401）',
          403 => '没有访问权限（403）',
          404 => '服务器路径不存在（404）',
          412 => '另一台设备已更新远端快照（412）',
          408 || 504 => '请求超时，请重试',
          _ => 'WebDAV 请求失败（HTTP ${response.status}）',
        },
        statusCode: response.status,
        retryable: retryable,
      );
    }
    return response;
  }

  Future<String> testConnection() async {
    settings.validate();
    await _request('PROPFIND', settings.base, {200, 207});
    return 'WebDAV 连接成功';
  }

  // 所有指向同一本地库的客户端共用写队列，不跨网络请求持有 SQLite 事务。
  Future<String> sync(AppDatabase db) => db.enqueue(() async {
    settings.validate();
    Uri dir = settings.base;
    for (final part in settings.directories) {
      dir = dir.replace(
        pathSegments: [
          ...dir.pathSegments.where((s) => s.isNotEmpty),
          part,
          '',
        ],
      );
      final BoundedResponse mkcol = await _request('MKCOL', dir, {
        200,
        201,
        301,
        405,
      });
      // 301 / 405 不能单独证明目标已是可访问目录，须用同源 PROPFIND Depth: 0 核实目录可用性。
      if (mkcol.status == 301 || mkcol.status == 405) {
        await _request('PROPFIND', dir, {200, 207});
      }
    }
    final file = dir.resolve('gemineko-sync-v1.json');
    final get = await _request('GET', file, {200, 404});
    final remote = get.status == 404 ? null : SyncSnapshot.decode(get.body);
    final local = await SyncSnapshot.read(db);
    final merged = remote == null
        ? local
        : SyncMerger.merge(
            local,
            remote,
            preserveLocalSurfaceMode: settings.preserveLocalSurfaceMode,
            nowMs: DateTime.now().millisecondsSinceEpoch,
          );
    final payload = merged.encode();
    if (utf8.encode(payload).length > maxJsonBytes) {
      throw const FormatException('合并快照超过 2 MiB，请精简后重试');
    }
    // 上传与落库前按下载端同等规则完整校验最终快照，杜绝向远端写入不可读文件。
    try {
      SyncSnapshot.decode(payload);
    } on FormatException {
      throw const FormatException('本地存在无效片源或进度记录，无法生成可同步快照，请检查片源地址');
    }
    await merged.apply(db);
    try {
      await _request(
        'PUT',
        file,
        {200, 201, 204},
        body: payload,
        previous: get,
      );
    } on NetworkFailure catch (e) {
      throw NetworkFailure(
        '本地已合并远端更新，但上传失败：${e.message}，请重试',
        statusCode: e.statusCode,
        retryable: e.retryable,
      );
    }
    final data = merged.data;
    final summary =
        '已同步 · 片源 ${data.sources.length} · 收藏 ${data.favorites.length} · 历史 ${data.history.length}';
    await settings.saveSyncResultIfCurrent(db, summary);
    return summary;
  });
}
