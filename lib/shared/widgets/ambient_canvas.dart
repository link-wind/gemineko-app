/// 纯代码氛围背景画布：极光柔光（双色 Mesh Aura + 抗色带微颗粒）、放映光束（影院斜向投影光束 + 轻暗角）与纯净底布。
///
/// 零外图资源、零常驻逐帧动画消耗；在 `GemiNekoSurfaceMode.oledBlack` 下严格输出纯粹 `#000000`
/// 不绘制任何彩色渐变或颗粒，确保 OLED 夜间观影省电与黑边融合。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';

/// 顶层壳与设置预览共用的氛围画布容器。
///
/// `child` 始终位于 `AnimatedSwitcher` 之外，切换背景风格时绝不重建页面状态或丢失滚动位置。
class GemiAmbientBackground extends StatelessWidget {
  const GemiAmbientBackground({
    super.key,
    required this.config,
    required this.child,
    this.compact = false,
  });

  final GemiNekoThemeConfig config;
  final Widget child;

  /// 为设置页微缩预览卡适当增强光斑可见度并降低颗粒点数。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isOled = config.surfaceMode == GemiNekoSurfaceMode.oledBlack;
    final bool isDark = config.surfaceMode.isDark;

    final Widget layer;
    if (isOled) {
      // OLED 纯黑直接卸载切换器与旧背景，零退场残留帧、严格纯黑 #000000。
      layer = const ColoredBox(
        key: ValueKey<String>('ambient-oled'),
        color: Color(0xFF000000),
      );
    } else {
      final Widget backdrop;
      if (config.backgroundStyle == GemiNekoBackgroundStyle.minimal) {
        backdrop = ColoredBox(
          key: const ValueKey<String>('ambient-minimal'),
          color: gemi.canvas,
        );
      } else if (config.backgroundStyle == GemiNekoBackgroundStyle.beam) {
        backdrop = _BeamBackdrop(
          key: const ValueKey<String>('ambient-beam'),
          gemi: gemi,
          isDark: isDark,
          compact: compact,
        );
      } else {
        backdrop = _AuroraBackdrop(
          key: const ValueKey<String>('ambient-aurora'),
          gemi: gemi,
          isDark: isDark,
          compact: compact,
        );
      }

      layer = GemiNekoMotion.reduced(context)
          ? backdrop
          : AnimatedSwitcher(
              duration: GemiNekoMotion.medium,
              switchInCurve: GemiNekoMotion.smoothOut,
              switchOutCurve: GemiNekoMotion.smoothOut,
              layoutBuilder:
                  (Widget? currentChild, List<Widget> previousChildren) {
                    return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[...previousChildren, ?currentChild],
                    );
                  },
              child: backdrop,
            );
    }

    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(
          child: IgnorePointer(child: RepaintBoundary(child: layer)),
        ),
        child,
      ],
    );
  }
}

/// 极光柔光：三点大半径和谐双色 Mesh 光晕 + 极微胶片抗色带颗粒。
///
/// 光晕分布兼顾顶部玻璃导航、底部悬浮液态玻璃岛与桌面侧栏，为液态玻璃提供真实色彩折射来源，
/// 同时控制中心阅读区亮度波动，保持全页面文字高对比可读。
class _AuroraBackdrop extends StatelessWidget {
  const _AuroraBackdrop({
    super.key,
    required this.gemi,
    required this.isDark,
    required this.compact,
  });

  final GemiNekoSemanticColors gemi;
  final bool isDark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color primary = GemiNekoTheme.ambientTintColor(
      gemi.accent,
      isDark: isDark,
    );
    final Color secondary = GemiNekoTheme.ambientTintColor(
      gemi.secondaryGlow,
      isDark: isDark,
    );
    final Color bridge = GemiNekoTheme.ambientTintColor(
      isDark
          ? (Color.lerp(gemi.ambientGlow, secondary, 0.45) ?? secondary)
          : (Color.lerp(primary, secondary, 0.50) ?? primary),
      isDark: isDark,
    );

    final double primaryPeak = isDark
        ? (compact ? 0.42 : 0.22)
        : (compact ? 0.28 : 0.15);
    final double secondaryPeak = isDark
        ? (compact ? 0.38 : 0.20)
        : (compact ? 0.25 : 0.14);
    final double bridgePeak = isDark
        ? (compact ? 0.24 : 0.14)
        : (compact ? 0.16 : 0.09);

    return ColoredBox(
      color: gemi.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.78, -0.88),
                radius: compact ? 1.18 : 1.06,
                stops: const <double>[0.0, 0.46, 1.0],
                colors: <Color>[
                  primary.withValues(alpha: primaryPeak),
                  primary.withValues(alpha: primaryPeak * 0.38),
                  primary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.86, 0.92),
                radius: compact ? 1.22 : 1.12,
                stops: const <double>[0.0, 0.50, 1.0],
                colors: <Color>[
                  secondary.withValues(alpha: secondaryPeak),
                  secondary.withValues(alpha: secondaryPeak * 0.36),
                  secondary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: isDark
                    ? const Alignment(-0.92, 0.28)
                    : const Alignment(0.76, -0.42),
                radius: compact ? 0.98 : 0.94,
                stops: const <double>[0.0, 0.54, 1.0],
                colors: <Color>[
                  bridge.withValues(alpha: bridgePeak),
                  bridge.withValues(alpha: bridgePeak * 0.34),
                  bridge.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          if (!gemi.reducedTransparency)
            CustomPaint(
              painter: _AmbientGrainPainter(
                isDark: isDark,
                pointCount: compact ? 96 : 380,
              ),
            ),
        ],
      ),
    );
  }
}

/// 放映光束：左上影院斜向投影光带 + 放映机光源柔晕 + 四周轻微影院暗角。
class _BeamBackdrop extends StatelessWidget {
  const _BeamBackdrop({
    super.key,
    required this.gemi,
    required this.isDark,
    required this.compact,
  });

  final GemiNekoSemanticColors gemi;
  final bool isDark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color primary = GemiNekoTheme.ambientTintColor(
      gemi.accent,
      isDark: isDark,
    );
    final Color secondary = GemiNekoTheme.ambientTintColor(
      gemi.secondaryGlow,
      isDark: isDark,
    );
    final double beamCore = isDark
        ? (compact ? 0.32 : 0.13)
        : (compact ? 0.22 : 0.11);
    final double beamTail = isDark
        ? (compact ? 0.22 : 0.09)
        : (compact ? 0.15 : 0.07);
    final double lampPeak = isDark
        ? (compact ? 0.40 : 0.15)
        : (compact ? 0.26 : 0.12);

    return ColoredBox(
      color: gemi.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(-1.0, -1.0),
                end: const Alignment(0.95, 0.88),
                stops: const <double>[0.0, 0.22, 0.48, 0.74, 1.0],
                colors: <Color>[
                  primary.withValues(alpha: beamCore * 0.45),
                  primary.withValues(alpha: beamCore),
                  secondary.withValues(alpha: beamTail),
                  secondary.withValues(alpha: beamTail * 0.25),
                  secondary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.88, -0.92),
                radius: compact ? 1.12 : 0.96,
                stops: const <double>[0.0, 0.48, 1.0],
                colors: <Color>[
                  primary.withValues(alpha: lampPeak),
                  primary.withValues(alpha: lampPeak * 0.34),
                  primary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.24,
                stops: const <double>[0.0, 0.62, 1.0],
                colors: <Color>[
                  Colors.transparent,
                  Colors.transparent,
                  Colors.black.withValues(alpha: isDark ? 0.26 : 0.045),
                ],
              ),
            ),
          ),
          if (!gemi.reducedTransparency)
            CustomPaint(
              painter: _AmbientGrainPainter(
                isDark: isDark,
                pointCount: compact ? 96 : 380,
              ),
            ),
        ],
      ),
    );
  }
}

/// 确定性 R2 低差异微颗粒绘制器：单次 `drawRawPoints` 柔化大面积渐变 8-bit 色带，无闪烁、低开销。
class _AmbientGrainPainter extends CustomPainter {
  const _AmbientGrainPainter({
    required this.isDark,
    required this.pointCount,
  });

  final bool isDark;
  final int pointCount;

  static const double _alphaX = 0.7548776662466927;
  static const double _alphaY = 0.5698402909980532;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || pointCount <= 0) return;
    final int lightCount = (pointCount + 1) ~/ 2;
    final int darkCount = pointCount ~/ 2;
    final Float32List lightPoints = Float32List(lightCount * 2);
    final Float32List darkPoints = Float32List(darkCount * 2);
    int lightIdx = 0;
    int darkIdx = 0;

    for (int i = 1; i <= pointCount; i++) {
      final double u = (0.5 + _alphaX * i) % 1.0;
      final double v = (0.5 + _alphaY * i) % 1.0;
      final double x = u * size.width;
      final double y = v * size.height;
      if (i.isOdd) {
        lightPoints[lightIdx++] = x;
        lightPoints[lightIdx++] = y;
      } else {
        darkPoints[darkIdx++] = x;
        darkPoints[darkIdx++] = y;
      }
    }

    final Paint lightPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.030 : 0.045)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.square;
    final Paint darkPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.032 : 0.022)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.square;

    if (lightPoints.isNotEmpty) {
      canvas.drawRawPoints(ui.PointMode.points, lightPoints, lightPaint);
    }
    if (darkPoints.isNotEmpty) {
      canvas.drawRawPoints(ui.PointMode.points, darkPoints, darkPaint);
    }
  }

  @override
  bool shouldRepaint(_AmbientGrainPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.pointCount != pointCount;
}
