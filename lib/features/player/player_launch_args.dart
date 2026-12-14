import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';

class PlayerLaunchArgs {
  const PlayerLaunchArgs(
    this.detail, {
    this.lineIndex = 0,
    this.episodeOrdinal = 1,
    this.initialPosition = Duration.zero,
    this.duration = Duration.zero,
    this.alternatives = const [],
  });
  final VodDetail detail;
  final List<VodSummary> alternatives;
  List<PlayLine> get lines => detail.playLines;
  final int lineIndex, episodeOrdinal;
  final Duration initialPosition, duration;

  static const String _labelSeparator = ' · ';

  static String formatEpisodeLabel(String lineName, String episodeTitle) =>
      lineName.isEmpty
      ? episodeTitle
      : '$lineName$_labelSeparator$episodeTitle';

  /// 校验历史记录与当前详情线路/剧集是否仍匹配，避免线路重排或插番导致续播错集。
  /// 返回匹配的 `(lineIndex, episodeOrdinal)`，若线路或剧集已变更/不唯一则返回 `null`。
  static ({int lineIndex, int episodeOrdinal})? resolveResumeTarget(
    VodDetail detail,
    WatchProgressData previous,
  ) {
    final List<PlayLine> lines = detail.playLines;
    if (lines.isEmpty || previous.episodeOrdinal < 1) return null;

    final String rawLabel = previous.episodeLabel.trim();
    final int sepIdx = rawLabel.indexOf(_labelSeparator);

    if (sepIdx > 0) {
      final String savedLineName = rawLabel.substring(0, sepIdx).trim();
      final String savedEpTitle = rawLabel
          .substring(sepIdx + _labelSeparator.length)
          .trim();
      final List<int> matchingLines = <int>[
        for (int i = 0; i < lines.length; i++)
          if (lines[i].name.trim() == savedLineName) i,
      ];
      if (matchingLines.isEmpty) return null;
      final int lineIdx = matchingLines.contains(previous.lineIndex)
          ? previous.lineIndex
          : (matchingLines.length == 1 ? matchingLines.first : -1);
      if (lineIdx < 0) return null;
      final List<PlayEpisode> eps = lines[lineIdx].episodes;
      if (previous.episodeOrdinal <= eps.length &&
          eps[previous.episodeOrdinal - 1].title.trim() == savedEpTitle) {
        return (lineIndex: lineIdx, episodeOrdinal: previous.episodeOrdinal);
      }
      final List<PlayEpisode> epMatches = eps
          .where((PlayEpisode e) => e.title.trim() == savedEpTitle)
          .toList();
      if (epMatches.length == 1) {
        return (lineIndex: lineIdx, episodeOrdinal: epMatches.first.ordinal);
      }
      return null;
    }

    // 兼容历史遗留的纯剧集标题格式：需原线路索引有效且剧集标题一致（若已记录）。
    if (previous.lineIndex < 0 || previous.lineIndex >= lines.length) {
      return null;
    }
    final List<PlayEpisode> eps = lines[previous.lineIndex].episodes;
    if (previous.episodeOrdinal > eps.length) return null;
    if (rawLabel.isNotEmpty &&
        eps[previous.episodeOrdinal - 1].title.trim() != rawLabel) {
      return null;
    }
    return (
      lineIndex: previous.lineIndex,
      episodeOrdinal: previous.episodeOrdinal,
    );
  }

  WatchProgressData progress(
    int index,
    int ordinal,
    Duration position, {
    Duration? durationOverride,
  }) => WatchProgressData(
    itemKey: detail.itemKey,
    sourceKey: detail.sourceKey,
    vodId: detail.vodId,
    title: detail.title,
    coverUrl: detail.cover,
    lineIndex: index,
    episodeOrdinal: ordinal,
    episodeLabel: formatEpisodeLabel(
      lines[index].name,
      lines[index].episodes[ordinal - 1].title,
    ),
    positionMs: position.inMilliseconds,
    durationMs:
        (durationOverride != null && durationOverride > Duration.zero
                ? durationOverride
                : duration)
            .inMilliseconds,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );
}
