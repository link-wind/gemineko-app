/// 客户端 HLS (.m3u8) 纯 Dart 广告切片清洗器。
///
/// 移植自 mangashelf (基线 0b72234) `web/src/lib/hlsAdFilter.ts` 与后端 `HlsPlaylistCleaner.java`：
/// - Master Playlist 透传（可选将子清单 URI 改写回本地微代理以二次清洗子清单）；
/// - 保守剔除 SCTE-35 (`CUE-OUT..CUE-IN`)、显式广告路径以及主内容 >50% 时的 ≤90s 异源不连续块；
/// - 触发 >40% 总时长或剩余 0 分片时触发防误删护栏中止剔除；
/// - 严格遵循 RFC 8216 §5.2：移除广告导致输出序列号偏移时，为无显式 IV= 的 AES-128 / SAMPLE-AES
///   分片动态补齐原始序列号 128-bit `IV=0x...`，防止跳广告后花屏或解密错位；
/// - 支持将保留分片及 KEY/MAP 相对 URI 重写为原始上游绝对 URL，确保播放器直连 CDN 下载媒体分片。
library;

const double _maxAdBlockDurationSec = 90.0;
const double _maxRemovalRatio = 0.40;
final RegExp _hasIvPattern = RegExp(r'(^|,)\s*IV=', caseSensitive: false);
final RegExp _encryptedKeyPattern =
    RegExp(r'METHOD=(AES-128|SAMPLE-AES)', caseSensitive: false);
final RegExp _adPathPattern = RegExp(
  r'(^|/)(ad|ads|advert|adv|guanggao)(/|\.|$)|([_-](ad|ads|advert)[_-])|([_-]ad\.(ts|m4s|mp4)$)',
  caseSensitive: false,
);
final RegExp _uriAttrPattern = RegExp(r'URI="([^"]+)"');

class HlsAdCleanStats {
  const HlsAdCleanStats({
    required this.removedSegments,
    required this.removedDurationSec,
    required this.guardAborted,
  });

  final int removedSegments;
  final int removedDurationSec;
  final bool guardAborted;
}

class HlsAdCleanResult extends HlsAdCleanStats {
  const HlsAdCleanResult({
    required this.playlist,
    required this.isMaster,
    required super.removedSegments,
    required super.removedDurationSec,
    required super.guardAborted,
  });

  final String playlist;
  final bool isMaster;
}

class _Segment {
  _Segment({
    required this.origSeq,
    required this.extinfLine,
    required this.durationSec,
    required this.extraTags,
    required this.keyLine,
    required this.mapLine,
    required this.rawUriLine,
    required this.resolvedUri,
    required this.hostAndDir,
    required this.scteAd,
    required this.explicitAdPath,
  });

  final int origSeq;
  final String extinfLine;
  final double durationSec;
  final List<String> extraTags;
  final String? keyLine;
  final String? mapLine;
  final String rawUriLine;
  final Uri? resolvedUri;
  final String hostAndDir;
  final bool scteAd;
  final bool explicitAdPath;
}

class _Block {
  final List<_Segment> segments = <_Segment>[];
  double totalDuration = 0;
  bool hasExplicitAdPath = false;
}

String stripBom(String input) {
  if (input.isNotEmpty && input.codeUnitAt(0) == 0xFEFF) {
    return input.substring(1);
  }
  return input;
}

double _parseExtinfDuration(String line) {
  final int comma = line.indexOf(',');
  final String raw =
      (comma > 8 ? line.substring(8, comma) : line.substring(8)).trim();
  final double? val = double.tryParse(raw);
  return (val != null && val.isFinite && val > 0) ? val : 0;
}

Uri? _resolveUriSafe(Uri? baseUri, String ref) {
  final String trimmed = ref.trim();
  if (trimmed.isEmpty) return null;
  try {
    final Uri parsed = Uri.parse(trimmed);
    if (parsed.hasScheme) return parsed;
    if (baseUri != null) return baseUri.resolveUri(parsed);
    return null;
  } catch (_) {
    return null;
  }
}

String _hostAndDirSignature(Uri? uri, String fallbackRef) {
  if (uri == null) {
    final int slash = fallbackRef.lastIndexOf('/');
    return slash >= 0 ? fallbackRef.substring(0, slash + 1) : '';
  }
  final String path = uri.path.isEmpty ? '/' : uri.path;
  final int slash = path.lastIndexOf('/');
  final String dir = slash >= 0 ? path.substring(0, slash + 1) : '/';
  return '${uri.host.toLowerCase()}$dir';
}

String _blockPrimarySignature(_Block block) {
  final Map<String, double> bySig = <String, double>{};
  for (final _Segment s in block.segments) {
    final double dur = s.durationSec > 0.1 ? s.durationSec : 0.1;
    bySig[s.hostAndDir] = (bySig[s.hostAndDir] ?? 0) + dur;
  }
  String best = '';
  double maxDur = -1;
  bySig.forEach((String sig, double dur) {
    if (dur > maxDur) {
      maxDur = dur;
      best = sig;
    }
  });
  return best;
}

String _rewriteTagUriAttr(String tagLine, Uri? baseUri) {
  if (baseUri == null || !tagLine.contains('URI="')) return tagLine;
  return tagLine.replaceAllMapped(_uriAttrPattern, (Match m) {
    final String rawRef = m.group(1) ?? '';
    final Uri? resolved = _resolveUriSafe(baseUri, rawRef);
    return resolved == null ? m.group(0)! : 'URI="$resolved"';
  });
}

String? _effectiveKeyLineForSegment(
  String? keyLine,
  int origSeq,
  int outSeq,
) {
  if (keyLine == null || origSeq == outSeq) return keyLine;
  if (!_encryptedKeyPattern.hasMatch(keyLine)) return keyLine;
  if (_hasIvPattern.hasMatch(keyLine)) return keyLine;
  final String hexSeq = origSeq.toRadixString(16).padLeft(32, '0');
  return '$keyLine,IV=0x$hexSeq';
}

String _rewritePlaylistUrisToAbsolute(
  List<String> rawLines,
  Uri? baseUri, {
  String Function(String absoluteUrl)? subPlaylistRewriter,
  bool isMaster = false,
}) {
  if (baseUri == null && subPlaylistRewriter == null) {
    return '${rawLines.join('\n')}\n';
  }
  final List<String> out = <String>[];
  for (final String raw in rawLines) {
    final String line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (isMaster &&
          subPlaylistRewriter != null &&
          line.contains('URI="') &&
          (line.startsWith('#EXT-X-MEDIA:') ||
              line.startsWith('#EXT-X-I-FRAME-STREAM-INF:'))) {
        out.add(line.replaceAllMapped(_uriAttrPattern, (Match m) {
          final Uri? resolved = _resolveUriSafe(baseUri, m.group(1) ?? '');
          if (resolved == null) return m.group(0)!;
          return 'URI="${subPlaylistRewriter(resolved.toString())}"';
        }));
      } else {
        out.add(_rewriteTagUriAttr(line, baseUri));
      }
      continue;
    }
    final Uri? resolved = _resolveUriSafe(baseUri, line);
    if (resolved == null) {
      out.add(line);
    } else if (isMaster && subPlaylistRewriter != null) {
      out.add(subPlaylistRewriter(resolved.toString()));
    } else {
      out.add(resolved.toString());
    }
  }
  return '${out.join('\n')}\n';
}

/// 清洗 HLS (.m3u8) 文本清单。
///
/// - [rewriteRelativeUris] 为 `true` 时，将保留分片及 KEY/MAP 的相对路径补全为原始上游绝对 URL
///   （供本地 `127.0.0.1` 微代理使用，使播放器直连 CDN 下载媒体分片）。
/// - [subPlaylistRewriter] 非空时，对 Master Playlist 中的子变体清单路径执行改写
///   （将其重新指向本地微代理，确保选定码率后的子清单同样经过广告清洗）。
HlsAdCleanResult cleanHlsPlaylist(
  String rawPlaylist,
  String baseUrl, {
  bool rewriteRelativeUris = false,
  String Function(String absoluteUrl)? subPlaylistRewriter,
}) {
  final String normalized = stripBom(rawPlaylist);
  final List<String> rawLines = normalized.split(RegExp(r'\r?\n'));
  final Uri? baseUri = baseUrl.trim().isEmpty ? null : Uri.tryParse(baseUrl);

  for (final String raw in rawLines) {
    final String line = raw.trim();
    if (line.startsWith('#EXT-X-STREAM-INF:') ||
        line.startsWith('#EXT-X-I-FRAME-STREAM-INF:')) {
      final String output = (rewriteRelativeUris || subPlaylistRewriter != null)
          ? _rewritePlaylistUrisToAbsolute(
              rawLines,
              baseUri,
              subPlaylistRewriter: subPlaylistRewriter,
              isMaster: true,
            )
          : rawPlaylist;
      return HlsAdCleanResult(
        playlist: output,
        isMaster: true,
        removedSegments: 0,
        removedDurationSec: 0,
        guardAborted: false,
      );
    }
  }

  final List<String> headerTags = <String>[];
  final List<_Block> blocks = <_Block>[];
  _Block currentBlock = _Block();

  bool seenSegmentArea = false;
  bool hasEndList = false;
  bool inCueOut = false;
  int baseMediaSequence = 0;
  int nextOrigSeq = 0;

  String? activeKeyLine;
  String? activeMapLine;
  String? pendingExtinf;
  double pendingDuration = 0;
  List<String> pendingExtras = <String>[];

  for (final String raw in rawLines) {
    final String line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-ENDLIST')) {
      hasEndList = true;
      continue;
    }
    if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:') && !seenSegmentArea) {
      final int? seq = int.tryParse(
        line.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim(),
      );
      baseMediaSequence = (seq != null && seq >= 0) ? seq : 0;
      nextOrigSeq = baseMediaSequence;
      headerTags.add(line);
      continue;
    }
    if (line.startsWith('#EXT-X-CUE-OUT')) {
      inCueOut = true;
      seenSegmentArea = true;
      continue;
    }
    if (line.startsWith('#EXT-X-CUE-IN')) {
      inCueOut = false;
      seenSegmentArea = true;
      continue;
    }
    if (line.startsWith('#EXT-X-DISCONTINUITY') &&
        !line.startsWith('#EXT-X-DISCONTINUITY-SEQUENCE')) {
      seenSegmentArea = true;
      if (currentBlock.segments.isNotEmpty) {
        blocks.add(currentBlock);
        currentBlock = _Block();
      }
      continue;
    }
    if (line.startsWith('#EXT-X-KEY:')) {
      activeKeyLine =
          rewriteRelativeUris ? _rewriteTagUriAttr(line, baseUri) : line;
      continue;
    }
    if (line.startsWith('#EXT-X-MAP:')) {
      activeMapLine =
          rewriteRelativeUris ? _rewriteTagUriAttr(line, baseUri) : line;
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      seenSegmentArea = true;
      pendingExtinf = line;
      pendingDuration = _parseExtinfDuration(line);
      continue;
    }
    if (line.startsWith('#')) {
      if (!seenSegmentArea) {
        headerTags.add(line);
      } else {
        pendingExtras.add(line);
      }
      continue;
    }

    seenSegmentArea = true;
    final Uri? resolved = _resolveUriSafe(baseUri, line);
    final String sig = _hostAndDirSignature(resolved, line);
    final String pathForCheck = resolved != null ? resolved.path : line;
    final bool explicitAd = _adPathPattern.hasMatch(pathForCheck);
    final _Segment seg = _Segment(
      origSeq: nextOrigSeq++,
      extinfLine: pendingExtinf ?? '#EXTINF:0,',
      durationSec: pendingDuration,
      extraTags: pendingExtras,
      keyLine: activeKeyLine,
      mapLine: activeMapLine,
      rawUriLine: line,
      resolvedUri: resolved,
      hostAndDir: sig,
      scteAd: inCueOut,
      explicitAdPath: explicitAd,
    );
    currentBlock.segments.add(seg);
    currentBlock.totalDuration += seg.durationSec;
    if (explicitAd) currentBlock.hasExplicitAdPath = true;
    pendingExtinf = null;
    pendingDuration = 0;
    pendingExtras = <String>[];
  }

  if (currentBlock.segments.isNotEmpty) {
    blocks.add(currentBlock);
  }

  double totalDuration = 0;
  int totalSegments = 0;
  final Map<String, double> durationBySig = <String, double>{};
  for (final _Block b in blocks) {
    totalDuration += b.totalDuration;
    totalSegments += b.segments.length;
    for (final _Segment s in b.segments) {
      final double dur = s.durationSec > 0.1 ? s.durationSec : 0.1;
      durationBySig[s.hostAndDir] = (durationBySig[s.hostAndDir] ?? 0) + dur;
    }
  }

  String dominantSig = '';
  double dominantDuration = 0;
  durationBySig.forEach((String sig, double dur) {
    if (dur > dominantDuration) {
      dominantDuration = dur;
      dominantSig = sig;
    }
  });
  final bool hasClearDominant = dominantSig.isNotEmpty &&
      totalDuration > 0 &&
      dominantDuration > totalDuration * 0.50;
  final bool hasNonAdPathBlock = blocks.any((_Block b) => !b.hasExplicitAdPath);

  final List<List<_Segment>> filteredBlocks = <List<_Segment>>[];
  int removedSegments = 0;
  double removedDuration = 0;

  for (final _Block block in blocks) {
    bool dropWholeBlock = false;
    if (blocks.length >= 2) {
      if (block.hasExplicitAdPath && hasNonAdPathBlock) {
        dropWholeBlock = true;
      } else if (hasClearDominant) {
        final String blockSig = _blockPrimarySignature(block);
        if (blockSig != dominantSig &&
            block.totalDuration <= _maxAdBlockDurationSec) {
          dropWholeBlock = true;
        }
      }
    }
    if (dropWholeBlock) {
      removedSegments += block.segments.length;
      removedDuration += block.totalDuration;
      continue;
    }
    final List<_Segment> kept = <_Segment>[];
    for (final _Segment seg in block.segments) {
      if (seg.scteAd) {
        removedSegments++;
        removedDuration += seg.durationSec;
      } else {
        kept.add(seg);
      }
    }
    if (kept.isNotEmpty) filteredBlocks.add(kept);
  }

  if (removedSegments == 0) {
    final String passthrough = rewriteRelativeUris
        ? _rewritePlaylistUrisToAbsolute(rawLines, baseUri)
        : rawPlaylist;
    return HlsAdCleanResult(
      playlist: passthrough,
      isMaster: false,
      removedSegments: 0,
      removedDurationSec: 0,
      guardAborted: false,
    );
  }

  final int keptSegments = totalSegments - removedSegments;
  if (keptSegments <= 0 ||
      (totalDuration > 0 && removedDuration > totalDuration * _maxRemovalRatio)) {
    final String passthrough = rewriteRelativeUris
        ? _rewritePlaylistUrisToAbsolute(rawLines, baseUri)
        : rawPlaylist;
    return HlsAdCleanResult(
      playlist: passthrough,
      isMaster: false,
      removedSegments: 0,
      removedDurationSec: 0,
      guardAborted: true,
    );
  }

  final List<String> out = <String>[];
  bool hasExtM3u = false;
  for (final String h in headerTags) {
    if (h == '#EXTM3U') hasExtM3u = true;
    out.add(h);
  }
  if (!hasExtM3u) out.insert(0, '#EXTM3U');

  int outSeq = baseMediaSequence;
  String? emittedKey;
  String? emittedMap;

  for (int bi = 0; bi < filteredBlocks.length; bi++) {
    if (bi > 0) {
      out.add('#EXT-X-DISCONTINUITY');
      emittedMap = null;
    }
    for (final _Segment seg in filteredBlocks[bi]) {
      final String? desiredKey =
          _effectiveKeyLineForSegment(seg.keyLine, seg.origSeq, outSeq);
      if (emittedKey != desiredKey) {
        if (desiredKey != null) {
          out.add(desiredKey);
        } else if (emittedKey != null) {
          out.add('#EXT-X-KEY:METHOD=NONE');
        }
        emittedKey = desiredKey;
      }
      if (emittedMap != seg.mapLine && seg.mapLine != null) {
        out.add(seg.mapLine!);
        emittedMap = seg.mapLine;
      }
      out.addAll(seg.extraTags);
      out.add(seg.extinfLine);
      if (rewriteRelativeUris && seg.resolvedUri != null) {
        out.add(seg.resolvedUri.toString());
      } else {
        out.add(seg.rawUriLine);
      }
      outSeq++;
    }
  }
  if (hasEndList) out.add('#EXT-X-ENDLIST');

  return HlsAdCleanResult(
    playlist: '${out.join('\n')}\n',
    isMaster: false,
    removedSegments: removedSegments,
    removedDurationSec: removedDuration.round(),
    guardAborted: false,
  );
}
