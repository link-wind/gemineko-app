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

class WavyProgressBar extends StatefulWidget {
  const WavyProgressBar({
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
  State<WavyProgressBar> createState() => _WavyProgressBarState();
}

class _WavyProgressBarState extends State<WavyProgressBar>
    with TickerProviderStateMixin {
  late final AnimationController phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final AnimationController amplitude = AnimationController(
    vsync: this,
    duration: GemiNekoMotion.medium,
  );
  late final AnimationController bubble = AnimationController(
    vsync: this,
    duration: GemiNekoMotion.fast,
  );
  late final Listenable _waveRepaint = Listenable.merge(<Listenable>[
    phase,
    amplitude,
  ]);

  @override
  void initState() {
    super.initState();
    sync();
  }

  @override
  void didUpdateWidget(WavyProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) sync();
  }

  void sync() {
    if (widget.isPlaying) {
      phase.repeat();
      amplitude.forward();
    } else {
      phase.stop();
      amplitude.reverse();
    }
  }

  @override
  void dispose() {
    phase.dispose();
    amplitude.dispose();
    bubble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double value = widget.value.clamp(0, 1);
    final String time = playbackTime(widget.duration * value);
    return Semantics(
      label: '播放进度',
      value: time,
      increasedValue: playbackTime(
        widget.duration * (value + 0.05).clamp(0, 1),
      ),
      decreasedValue: playbackTime(
        widget.duration * (value - 0.05).clamp(0, 1),
      ),
      slider: true,
      onIncrease: () {
        final double next = (value + 0.05).clamp(0, 1);
        widget.onChanged(next);
        widget.onChangeEnd?.call(next);
      },
      onDecrease: () {
        final double next = (value - 0.05).clamp(0, 1);
        widget.onChanged(next);
        widget.onChangeEnd?.call(next);
      },
      child: LayoutBuilder(
        builder: (context, box) {
          double lastRatio = value;
          double seek(Offset position) {
            bubble.value = 1;
            lastRatio = (position.dx / box.maxWidth).clamp(0, 1);
            widget.onChanged(lastRatio);
            return lastRatio;
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final double ratio = seek(details.localPosition);
              widget.onChangeEnd?.call(ratio);
              bubble.reverse();
            },
            onHorizontalDragStart: (details) => seek(details.localPosition),
            onHorizontalDragUpdate: (details) => seek(details.localPosition),
            onHorizontalDragEnd: (_) {
              widget.onChangeEnd?.call(lastRatio);
              bubble.reverse();
            },
            onHorizontalDragCancel: () {
              widget.onChangeEnd?.call(lastRatio);
              bubble.reverse();
            },
            child: SizedBox(
              height: widget.compact ? 44 : 58,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: widget.compact ? 24 : 30,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _WavePainter(
                          _waveRepaint,
                          phase,
                          amplitude,
                          value,
                          widget.bufferedValue.clamp(0.0, 1.0),
                          GemiNekoTheme.glassActiveAccent(
                            context.gemiColors.accent,
                            isDark: true,
                          ),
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
                      opacity: bubble,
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

class _WavePainter extends CustomPainter {
  _WavePainter(
    Listenable repaint,
    this.phase,
    this.amplitude,
    this.value,
    this.bufferedValue,
    this.color,
  ) : super(repaint: repaint);
  final Animation<double> phase;
  final Animation<double> amplitude;
  final double value;
  final double bufferedValue;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final double middle = size.height / 2;
    final double end = value * size.width;
    final double bufferedEnd = bufferedValue * size.width;
    final Paint brush = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..color = const Color(0x7AFFFFFF);
    if (end + 10 < size.width) {
      canvas.drawLine(
        Offset(end + 10, middle),
        Offset(size.width, middle),
        brush,
      );
      if (bufferedEnd > end + 10) {
        canvas.drawLine(
          Offset(end + 10, middle),
          Offset(math.min(bufferedEnd, size.width), middle),
          brush..color = const Color(0xB3FFFFFF),
        );
      }
    }
    final Path line = Path()..moveTo(0, middle);
    for (double x = 2; x < end; x += 3) {
      final double taper = math.min(1.0, math.min(x, end - x) / 10);
      line.lineTo(
        x,
        middle +
            4 *
                amplitude.value *
                taper *
                math.sin(2 * math.pi * (x / 32 - phase.value)),
      );
    }
    canvas.drawPath(line..lineTo(end, middle), brush..color = color);
    canvas.drawLine(
      Offset(end, middle - 9),
      Offset(end, middle + 9),
      brush..strokeWidth = 6,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.value != value ||
      old.bufferedValue != bufferedValue ||
      old.color != color;
}
