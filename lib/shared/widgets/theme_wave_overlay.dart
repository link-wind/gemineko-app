import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';

/// 主题色切换圆形波纹扩散层：从点击坐标向外扫过全屏，赋予换肤实体感。
class ThemeWaveOverlay extends ConsumerStatefulWidget {
  const ThemeWaveOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ThemeWaveOverlay> createState() => _ThemeWaveOverlayState();
}

class _ThemeWaveOverlayState extends ConsumerState<ThemeWaveOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: GemiNekoMotion.themeWave,
  );

  Color? _waveColor;
  Offset _localOrigin = Offset.zero;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startWave(ThemeWaveEvent event) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _localOrigin = box.globalToLocal(event.origin);
    } else {
      _localOrigin = event.origin;
    }
    setState(() {
      _waveColor = event.color;
    });
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final bool isOled =
        ref.watch(themeConfigProvider).surfaceMode ==
        GemiNekoSurfaceMode.oledBlack;
    ref.listen<GemiNekoSurfaceMode>(
      themeConfigProvider.select((GemiNekoThemeConfig c) => c.surfaceMode),
      (_, GemiNekoSurfaceMode next) {
        if (next == GemiNekoSurfaceMode.oledBlack && _waveColor != null) {
          _controller.reset();
          setState(() => _waveColor = null);
        }
      },
    );
    ref.listen<ThemeWaveEvent?>(themeWaveProvider,
        (ThemeWaveEvent? prev, ThemeWaveEvent? next) {
      if (next != null && next.sequence != prev?.sequence) {
        if (ref.read(themeConfigProvider).surfaceMode ==
            GemiNekoSurfaceMode.oledBlack) {
          return;
        }
        _startWave(next);
      }
    });

    return Stack(
      children: <Widget>[
        widget.child,
        if (_waveColor != null && !isOled)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? child) {
                  if (!_controller.isAnimating && _controller.value == 0) {
                    return const SizedBox.shrink();
                  }
                  if (_controller.isCompleted) {
                    return const SizedBox.shrink();
                  }
                  final double t =
                      GemiNekoMotion.smoothOut.transform(_controller.value);
                  final double opacity =
                      (1.0 - t).clamp(0.0, 1.0) * 0.48;
                  return CustomPaint(
                    painter: _RadialWavePainter(
                      center: _localOrigin,
                      progress: t,
                      color: _waveColor!.withValues(alpha: opacity),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _RadialWavePainter extends CustomPainter {
  const _RadialWavePainter({
    required this.center,
    required this.progress,
    required this.color,
  });

  final Offset center;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double maxRadius = _farthestCornerDistance(center, size) * 1.45;
    final double radius = maxRadius * progress;
    if (radius <= 0) return;

    final Paint paint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          color,
          color.withValues(alpha: color.a * 0.72),
          color.withValues(alpha: 0),
        ],
        stops: const <double>[0.0, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawCircle(center, radius, paint);
  }

  double _farthestCornerDistance(Offset origin, Size size) {
    final List<Offset> corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    double maxDist = 0;
    for (final Offset c in corners) {
      final double d = (c - origin).distance;
      if (d > maxDist) maxDist = d;
    }
    return math.max(maxDist, 1.0);
  }

  @override
  bool shouldRepaint(covariant _RadialWavePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.center != center;
  }
}
