import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';

String playbackTime(Duration duration) {
  final int totalSec = duration.inSeconds.abs();
  final int hours = totalSec ~/ 3600;
  final int minutes = (totalSec % 3600) ~/ 60;
  final int seconds = totalSec % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

/// 兼容别名，避免旧测试引用失效；组件本身已彻底移除波浪特效，采用极简平直细轨。
typedef WavyProgressBar = PlaybackProgressBar;

/// 极简平直播放器进度条（无波浪动画，支持点击/拖动定位、缓冲轨与悬浮时间气泡）。
class PlaybackProgressBar extends StatefulWidget {
  const PlaybackProgressBar({
    super.key,
    required this.value,
    required this.duration,
    required this.isPlaying,
    required this.onChanged,
    this.onChangeEnd,
    this.bufferedValue = 0.0,
    this.compact = false,
  });

  final double value;
  final double bufferedValue;
  final Duration duration;
  final bool isPlaying;
  final bool compact;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<PlaybackProgressBar> createState() => _PlaybackProgressBarState();
}

class _PlaybackProgressBarState extends State<PlaybackProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bubble = AnimationController(
    vsync: this,
    duration: GemiNekoMotion.fast,
  );
  bool _dragging = false;

  @override
  void dispose() {
    _bubble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double value = widget.value.clamp(0.0, 1.0);
    final double buffered = widget.bufferedValue.clamp(0.0, 1.0);
    final String time = playbackTime(widget.duration * value);
    final Color activeColor = GemiNekoTheme.glassActiveAccent(
      context.gemiColors.accent,
      isDark: true,
    );
    return Semantics(
      label: '播放进度',
      value: time,
      increasedValue: playbackTime(
        widget.duration * (value + 0.05).clamp(0.0, 1.0),
      ),
      decreasedValue: playbackTime(
        widget.duration * (value - 0.05).clamp(0.0, 1.0),
      ),
      slider: true,
      onIncrease: () {
        final double next = (value + 0.05).clamp(0.0, 1.0);
        widget.onChanged(next);
        widget.onChangeEnd?.call(next);
      },
      onDecrease: () {
        final double next = (value - 0.05).clamp(0.0, 1.0);
        widget.onChanged(next);
        widget.onChangeEnd?.call(next);
      },
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          double lastRatio = value;
          double seek(Offset position) {
            if (!_dragging) setState(() => _dragging = true);
            _bubble.value = 1;
            lastRatio = box.maxWidth <= 0
                ? 0.0
                : (position.dx / box.maxWidth).clamp(0.0, 1.0);
            widget.onChanged(lastRatio);
            return lastRatio;
          }

          void endSeek() {
            if (_dragging) setState(() => _dragging = false);
            widget.onChangeEnd?.call(lastRatio);
            _bubble.reverse();
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (TapUpDetails details) {
              seek(details.localPosition);
              endSeek();
            },
            onHorizontalDragStart: (DragStartDetails details) =>
                seek(details.localPosition),
            onHorizontalDragUpdate: (DragUpdateDetails details) =>
                seek(details.localPosition),
            onHorizontalDragEnd: (_) => endSeek(),
            onHorizontalDragCancel: endSeek,
            child: SizedBox(
              height: widget.compact ? 42 : 52,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: widget.compact ? 22 : 26,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _LinearTrackPainter(
                          value: value,
                          bufferedValue: buffered,
                          activeColor: activeColor,
                          dragging: _dragging,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: widget.compact ? 0 : 2,
                    left: ((box.maxWidth - 68) * value).clamp(
                      0.0,
                      math.max(0.0, box.maxWidth - 68),
                    ),
                    width: 68,
                    child: FadeTransition(
                      opacity: _bubble,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.gemiColors.isOled
                              ? const Color(0xFF000000)
                              : Colors.black87,
                          borderRadius: BorderRadius.circular(12),
                          border: context.gemiColors.isOled
                              ? Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  width: 0.6,
                                )
                              : null,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            time,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LinearTrackPainter extends CustomPainter {
  const _LinearTrackPainter({
    required this.value,
    required this.bufferedValue,
    required this.activeColor,
    required this.dragging,
  });

  final double value;
  final double bufferedValue;
  final Color activeColor;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final double midY = size.height / 2;
    final double trackHeight = dragging ? 4.5 : 3.5;
    final double radius = trackHeight / 2;
    final double endX = (value * size.width).clamp(0.0, size.width);
    final double bufferedX = (bufferedValue * size.width).clamp(0.0, size.width);

    // 1. 底轨
    final RRect baseRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(0, midY - radius, size.width, midY + radius),
      Radius.circular(radius),
    );
    canvas.drawRRect(baseRect, Paint()..color = const Color(0x4DFFFFFF));

    // 2. 缓冲轨
    if (bufferedX > endX) {
      final RRect bufRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(0, midY - radius, bufferedX, midY + radius),
        Radius.circular(radius),
      );
      canvas.drawRRect(bufRect, Paint()..color = const Color(0x7AFFFFFF));
    }

    // 3. 已播放平直进度轨
    if (endX > 0) {
      final RRect activeRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(0, midY - radius, endX, midY + radius),
        Radius.circular(radius),
      );
      canvas.drawRRect(activeRect, Paint()..color = activeColor);
    }

    // 4. 圆形拖动手柄（拖动时略放大提升手感）
    final double thumbRadius = dragging ? 7.0 : 5.5;
    final double clampedThumbX = endX.clamp(
      thumbRadius,
      math.max(thumbRadius, size.width - thumbRadius),
    );
    canvas.drawCircle(
      Offset(clampedThumbX, midY),
      thumbRadius + 1.0,
      Paint()..color = const Color(0x40000000),
    );
    canvas.drawCircle(
      Offset(clampedThumbX, midY),
      thumbRadius,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_LinearTrackPainter old) =>
      old.value != value ||
      old.bufferedValue != bufferedValue ||
      old.activeColor != activeColor ||
      old.dragging != dragging;
}
