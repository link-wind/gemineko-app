/// 纯 Dart 剧集离线缓存任务数据模型（仅本机沙盒持久化，不同步至云端或备份）。
library;

import 'dart:convert';

enum OfflineDownloadStatus {
  queued('排队中'),
  downloading('下载中'),
  paused('已暂停'),
  completed('已缓存'),
  failed('失败');

  const OfflineDownloadStatus(this.label);
  final String label;
}

class OfflineEpisodeTask {
  const OfflineEpisodeTask({
    required this.taskId,
    required this.sourceKey,
    required this.sourceName,
    required this.vodId,
    required this.title,
    this.coverUrl = '',
    required this.lineIndex,
    required this.lineName,
    required this.episodeOrdinal,
    required this.episodeLabel,
    required this.sourceUrl,
    required this.kind,
    this.headers = const <String, String>{},
    required this.status,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.completedSegments = 0,
    this.totalSegments = 0,
    required this.localDirName,
    this.entryFileName = '',
    this.errorMessage = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String taskId;
  final String sourceKey;
  final String sourceName;
  final String vodId;
  final String title;
  final String coverUrl;
  final int lineIndex;
  final String lineName;
  final int episodeOrdinal;
  final String episodeLabel;
  final String sourceUrl;
  final String kind;
  final Map<String, String> headers;
  final OfflineDownloadStatus status;
  final int downloadedBytes;
  final int totalBytes;
  final int completedSegments;
  final int totalSegments;
  final String localDirName;
  final String entryFileName;
  final String errorMessage;
  final int createdAt;
  final int updatedAt;

  String get itemKey => '$sourceKey:$vodId';

  bool get isCompleted =>
      status == OfflineDownloadStatus.completed && entryFileName.isNotEmpty;

  bool get isActive =>
      status == OfflineDownloadStatus.queued ||
      status == OfflineDownloadStatus.downloading;

  double? get progress {
    if (status == OfflineDownloadStatus.completed) return 1.0;
    if (totalSegments > 0) {
      return (completedSegments / totalSegments).clamp(0.0, 1.0);
    }
    if (totalBytes > 0) {
      return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
    }
    return null;
  }

  static String buildTaskId({
    required String sourceKey,
    required String vodId,
    required String lineName,
    required int episodeOrdinal,
  }) => '$sourceKey|$vodId|${lineName.trim()}|$episodeOrdinal';

  /// 为任务生成确定性、纯 ASCII 安全目录名，彻底避免路径穿越与系统非法字符。
  static String dirNameForTaskId(String taskId) {
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    for (final int byte in utf8.encode(taskId)) {
      h1 ^= byte;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (byte + 31);
      h2 = ((h2 * 0x85ebca6b) ^ (h2 >> 13)) & 0xffffffff;
    }
    return 'ep_${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}';
  }

  static final RegExp _safeDirRe = RegExp(r'^[a-zA-Z0-9_-]{1,80}$');
  static final RegExp _safeFileRe = RegExp(r'^[a-zA-Z0-9_.-]{1,120}$');

  static bool isSafeDirName(String name) => _safeDirRe.hasMatch(name);

  static bool isSafeFileName(String name) =>
      _safeFileRe.hasMatch(name) &&
      name != '.' &&
      name != '..' &&
      !name.contains('..');

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  OfflineEpisodeTask copyWith({
    OfflineDownloadStatus? status,
    int? downloadedBytes,
    int? totalBytes,
    int? completedSegments,
    int? totalSegments,
    String? entryFileName,
    String? errorMessage,
    int? updatedAt,
  }) {
    return OfflineEpisodeTask(
      taskId: taskId,
      sourceKey: sourceKey,
      sourceName: sourceName,
      vodId: vodId,
      title: title,
      coverUrl: coverUrl,
      lineIndex: lineIndex,
      lineName: lineName,
      episodeOrdinal: episodeOrdinal,
      episodeLabel: episodeLabel,
      sourceUrl: sourceUrl,
      kind: kind,
      headers: headers,
      status: status ?? this.status,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      completedSegments: completedSegments ?? this.completedSegments,
      totalSegments: totalSegments ?? this.totalSegments,
      localDirName: localDirName,
      entryFileName: entryFileName ?? this.entryFileName,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'taskId': taskId,
    'sourceKey': sourceKey,
    'sourceName': sourceName,
    'vodId': vodId,
    'title': title,
    'coverUrl': coverUrl,
    'lineIndex': lineIndex,
    'lineName': lineName,
    'episodeOrdinal': episodeOrdinal,
    'episodeLabel': episodeLabel,
    'sourceUrl': sourceUrl,
    'kind': kind,
    'headers': headers,
    'status': status.name,
    'downloadedBytes': downloadedBytes,
    'totalBytes': totalBytes,
    'completedSegments': completedSegments,
    'totalSegments': totalSegments,
    'localDirName': localDirName,
    'entryFileName': entryFileName,
    'errorMessage': errorMessage,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  static OfflineEpisodeTask? tryFromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final String taskId = (raw['taskId'] as String? ?? '').trim();
    final String sourceKey = (raw['sourceKey'] as String? ?? '').trim();
    final String vodId = (raw['vodId'] as String? ?? '').trim();
    final String title = (raw['title'] as String? ?? '').trim();
    final String sourceUrl = (raw['sourceUrl'] as String? ?? '').trim();
    final String kind = (raw['kind'] as String? ?? '').trim();
    final String dir = (raw['localDirName'] as String? ?? '').trim();
    final String entry = (raw['entryFileName'] as String? ?? '').trim();
    if (taskId.isEmpty ||
        sourceKey.isEmpty ||
        vodId.isEmpty ||
        title.isEmpty ||
        sourceUrl.isEmpty ||
        kind.isEmpty ||
        !isSafeDirName(dir) ||
        (entry.isNotEmpty && !isSafeFileName(entry))) {
      return null;
    }
    final OfflineDownloadStatus status = OfflineDownloadStatus.values
        .where((s) => s.name == raw['status'])
        .firstOrNull ?? OfflineDownloadStatus.paused;
    final Map<String, String> headers = <String, String>{};
    if (raw['headers'] is Map) {
      for (final MapEntry<Object?, Object?> e
          in (raw['headers'] as Map).entries) {
        if (e.key is String && e.value is String) {
          headers[e.key! as String] = e.value! as String;
        }
      }
    }
    return OfflineEpisodeTask(
      taskId: taskId,
      sourceKey: sourceKey,
      sourceName: (raw['sourceName'] as String? ?? '').trim(),
      vodId: vodId,
      title: title,
      coverUrl: (raw['coverUrl'] as String? ?? '').trim(),
      lineIndex: (raw['lineIndex'] as int?) ?? 0,
      lineName: (raw['lineName'] as String? ?? '').trim(),
      episodeOrdinal: ((raw['episodeOrdinal'] as int?) ?? 1).clamp(1, 99999),
      episodeLabel: (raw['episodeLabel'] as String? ?? '').trim(),
      sourceUrl: sourceUrl,
      kind: kind,
      headers: Map<String, String>.unmodifiable(headers),
      status: status,
      downloadedBytes: ((raw['downloadedBytes'] as int?) ?? 0).clamp(
        0,
        1 << 40,
      ),
      totalBytes: ((raw['totalBytes'] as int?) ?? 0).clamp(0, 1 << 40),
      completedSegments: ((raw['completedSegments'] as int?) ?? 0).clamp(
        0,
        100000,
      ),
      totalSegments: ((raw['totalSegments'] as int?) ?? 0).clamp(0, 100000),
      localDirName: dir,
      entryFileName: entry,
      errorMessage: (raw['errorMessage'] as String? ?? '').trim(),
      createdAt: (raw['createdAt'] as int?) ?? 0,
      updatedAt: (raw['updatedAt'] as int?) ?? 0,
    );
  }
}
