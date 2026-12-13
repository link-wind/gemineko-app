import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// 纯本地的空片库画面，复用于播放器交互预览。
class MoonScene extends StatelessWidget {
  const MoonScene({super.key, this.anime = false});
  final bool anime;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _MoonPainter(
        context.gemiColors.accent,
        context.gemiColors.canvas,
        anime,
      ),
      size: Size.infinite,
    ),
  );
}

class _MoonPainter extends CustomPainter {
  const _MoonPainter(this.accent, this.ground, this.anime);
  final Color accent;
  final Color ground;
  final bool anime;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = math.min(size.width / 360, size.height / 250);
    final Color ink = ground.computeLuminance() > 0.5
        ? const Color(0xff192637)
        : ground;
    final Color light = Color.lerp(accent, Colors.white, 0.65)!;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    final double edge = size.width / scale / 2;
    final Paint brush = Paint();
    const Offset moon = Offset(0, -15);
    canvas.drawCircle(
      moon,
      205,
      brush
        ..shader = RadialGradient(
          colors: [accent.withValues(alpha: 0.55), accent.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: moon, radius: 205)),
    );
    canvas.drawCircle(
      moon,
      76,
      brush
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, light, accent],
        ).createShader(Rect.fromCircle(center: moon, radius: 76)),
    );
    brush.shader = null;
    final math.Random random = math.Random(18);
    for (int i = 0; i < 85; i++) {
      final Offset p = Offset(
        random.nextDouble() * 500 - 250,
        random.nextDouble() * 154 - 116,
      );
      if ((p - moon).distance < 85) continue;
      canvas.drawCircle(
        p,
        random.nextDouble() * 1.35,
        brush..color = light.withValues(alpha: 0.72),
      );
    }
    for (final Offset star in [
      const Offset(-119, -49),
      const Offset(96, -80),
      const Offset(137, 1),
    ]) {
      canvas.save();
      canvas.translate(star.dx, star.dy);
      canvas.drawPath(
        Path()
          ..moveTo(0, -8)
          ..quadraticBezierTo(1, -1, 6, 0)
          ..quadraticBezierTo(1, 1, 0, 8)
          ..quadraticBezierTo(-1, 1, -6, 0)
          ..quadraticBezierTo(-1, -1, 0, -8),
        brush..color = light,
      );
      canvas.restore();
    }
    for (int i = 0; i < 3; i++) {
      final Path hills = Path()..moveTo(-edge, 125);
      for (double x = -edge; x <= edge + 4; x += 4) {
        final double y =
            27 +
            22 * i +
            math.sin(x / 45 + 2 * i) * 13 +
            math.cos(x / 17 + i) * 6 +
            random.nextDouble() * 2;
        hills.lineTo(x, y);
      }
      canvas.drawPath(
        hills
          ..lineTo(edge, 125)
          ..close(),
        brush..color = Color.lerp(accent, ink, 0.54 + i * 0.18)!,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(-edge, 95)
        ..quadraticBezierTo(-40, 37, 42, 54)
        ..lineTo(edge, 100)
        ..lineTo(edge, 125)
        ..lineTo(-edge, 125)
        ..close(),
      brush..color = ink,
    );
    // 猫的剪影与卷尾。
    canvas.save();
    if (anime) canvas.scale(-1, 1);
    canvas.drawPath(
      Path()
        ..moveTo(-20, 58)
        ..cubicTo(-32, 31, -7, 20, -13, 5)
        ..quadraticBezierTo(-27, -4, -22, -33)
        ..lineTo(-8, -23)
        ..quadraticBezierTo(0, -26, 10, -23)
        ..lineTo(23, -34)
        ..quadraticBezierTo(28, -5, 12, 5)
        ..cubicTo(9, 21, 32, 32, 21, 58)
        ..close(),
      brush,
    );
    canvas.drawPath(
      Path()
        ..moveTo(10, 48)
        ..cubicTo(54, 63, 40, 20, 65, 32),
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    brush.style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTRB(-edge, 55, edge, size.height / scale / 2),
      brush
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ground.withValues(alpha: 0), ground],
        ).createShader(const Rect.fromLTRB(0, 55, 1, 120)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MoonPainter old) =>
      old.accent != accent || old.ground != ground || old.anime != anime;
}
