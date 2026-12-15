import 'dart:math' as math;
import 'dart:ui' as ui show FragmentShader, ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import 'expressive_buttons.dart';
import 'liquid_glass_shader.dart';

const destinations = [
  ('发现', Icons.explore_outlined, Icons.explore),
  ('片库', Icons.grid_view_outlined, Icons.grid_view_rounded),
  ('片架', Icons.bookmark_border_rounded, Icons.bookmark_rounded),
  ('设置', Icons.settings_outlined, Icons.settings_rounded),
];

/// 对称 4 等分液态玻璃悬浮底岛（发现 / 片库 / 片架 / 设置）。
///
/// 采用中性水晶光学玻璃壳体 + 可滑动内嵌透明折射透镜，无荧光彩边阴影，
/// 保持对称 4 格移动端布局；支持 iOS 26 风格的向下滚动自动收拢为紧凑玻璃胶囊，
/// 向上滚动或轻点胶囊即时弹簧展开。
class FloatingGlassDock extends StatelessWidget {
  const FloatingGlassDock({
    super.key,
    required this.index,
    required this.onChanged,
    this.visible = true,
    this.minimized = false,
    this.onExpand,
  });

  static const double dockHeight = 62;
  static const double compactHeight = 46;
  static const double dockPadding = 5;
  static const double dockRadius = 31;
  static const double compactRadius = 23;

  final int index;
  final ValueChanged<int> onChanged;
  final bool visible;
  final bool minimized;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool translucentLens =
        !gemi.reducedTransparency && !gemi.isOled && gemi.glassIntensity > 0.02;
    final Color activeColor = translucentLens
        ? GemiNekoTheme.glassActiveAccent(gemi.accent, isDark: isDark)
        : gemi.readableAccent;
    final Color subtleColor = isDark
        ? Colors.white.withValues(alpha: 0.64)
        : const Color(0xFF141821).withValues(alpha: 0.62);
    final int safeIndex = index.clamp(0, destinations.length - 1);
    final (String label, IconData _, IconData activeIcon) =
        destinations[safeIndex];
    final Duration morphDuration = GemiNekoMotion.resolve(
      context,
      GemiNekoMotion.medium,
    );
    final Duration switchDuration = GemiNekoMotion.resolve(
      context,
      const Duration(milliseconds: 180),
    );

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 2),
        duration: morphDuration,
        curve: GemiNekoMotion.smoothOut,
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final double expandedWidth = math.min(box.maxWidth, 420.0);
              final double compactWidth = math.min(box.maxWidth, 146.0);
              final double targetWidth = minimized
                  ? compactWidth
                  : expandedWidth;
              final double targetHeight = minimized
                  ? compactHeight
                  : dockHeight;

              return AnimatedContainer(
                duration: morphDuration,
                curve: GemiNekoMotion.springOvershoot,
                width: targetWidth,
                height: targetHeight,
                child: GlassPanel(
                  radius: minimized ? compactRadius : dockRadius,
                  refractionStrength: 1.0,
                  rimStrength: 1.05,
                  elevated: true,
                  child: AnimatedSwitcher(
                    duration: switchDuration,
                    switchInCurve: GemiNekoMotion.smoothOut,
                    switchOutCurve: Curves.easeOut,
                    child: minimized
                        ? Semantics(
                            key: const Key('dock-minimized-pill'),
                            button: true,
                            label: '展开导航栏',
                            child: Tooltip(
                              message: '展开导航栏',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(
                                  compactRadius,
                                ),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onExpand?.call();
                                },
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          activeIcon,
                                          size: 19,
                                          color: activeColor,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: activeColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.keyboard_arrow_up_rounded,
                                          size: 16,
                                          color: subtleColor,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : Padding(
                            key: const Key('dock-expanded-tabs'),
                            padding: const EdgeInsets.all(dockPadding),
                            child: SlidingSelection(
                              index: safeIndex,
                              height: dockHeight - dockPadding * 2,
                              liquidPill: true,
                              draggable: true,
                              onChanged: onChanged,
                              children: [
                                for (int i = 0; i < destinations.length; i++)
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          i == safeIndex
                                              ? destinations[i].$3
                                              : destinations[i].$2,
                                          size: 22,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          destinations[i].$1,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.1,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 光学液态玻璃（Liquid Glass）容器：
/// - 在 Impeller GPU 后端且通透度充足时，运行 `shaders/liquid_glass.frag` 实现真实
///   曲面透镜倒角折射、RGB 边缘色散与 15 点裁剪自适应对比度材质；
/// - 在测试环境、非 Impeller 后端或低强度档位下，使用色彩鲜活光学模糊滤镜
///   （`ImageFilter.compose(ColorFilter.matrix, ImageFilter.blur)`）避免发灰发闷；
/// - 始终叠加抗锯齿双层矢量镜面高光棱边（`SpecularRimPainter`）与干净中性双层投影；
/// - 所有状态下保持子节点 `Element` 树深度完全恒定，切换透明度或着色器就绪时零状态丢失。
class GlassPanel extends StatefulWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 24,
    this.blurSigma = 12,
    this.refractionStrength = 1.0,
    this.rimStrength = 1.0,
    this.elevated = false,
    this.forceDark = false,
  });

  final Widget child;
  final double radius;
  final double blurSigma;
  final double refractionStrength;
  final double rimStrength;
  final bool elevated;
  final bool forceDark;

  @override
  State<GlassPanel> createState() => _GlassPanelState();
}

class _GlassPanelState extends State<GlassPanel> {
  ui.FragmentShader? _shader;
  bool _loadingShader = false;

  @override
  void initState() {
    super.initState();
    _ensureShader();
  }

  void _ensureShader() {
    if (_shader != null || _loadingShader) return;
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    final ui.FragmentShader? immediate = LiquidGlassShader.instantiate();
    if (immediate != null) {
      _shader = immediate;
      return;
    }
    _loadingShader = true;
    LiquidGlassShader.warmUp().then((_) {
      _loadingShader = false;
      if (!mounted || _shader != null) return;
      final ui.FragmentShader? loaded = LiquidGlassShader.instantiate();
      if (loaded != null) {
        setState(() => _shader = loaded);
      }
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark =
        widget.forceDark || Theme.of(context).brightness == Brightness.dark;
    final double strength = gemi.glassIntensity.clamp(0.0, 1.0);
    final bool opaque =
        gemi.reducedTransparency ||
        gemi.isOled ||
        strength <= 0.02 ||
        MediaQuery.highContrastOf(context);
    final BorderRadius corners = BorderRadius.circular(widget.radius);
    final double dpr = MediaQuery.devicePixelRatioOf(context);

    if (!opaque && _shader == null) {
      _ensureShader();
    }

    // 中性双层物理阴影（无荧光染色外发光，贴近真实浮空玻璃层次）
    final List<BoxShadow>? shadows = widget.elevated
        ? (isDark
              ? const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x59000000),
                    blurRadius: 30,
                    offset: Offset(0, 12),
                  ),
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x1C000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ])
        : null;

    final bool useLensShader =
        !opaque && _shader != null && strength >= 0.40;

    final ui.ImageFilter backdropFilter;
    final Color veilColor;
    final Gradient? surfaceGlaze;

    if (opaque) {
      backdropFilter = ui.ImageFilter.blur(sigmaX: 0, sigmaY: 0);
      veilColor = widget.forceDark
          ? const Color(0xF51A1C24)
          : gemi.elevatedSurface;
      surfaceGlaze = null;
    } else if (useLensShader) {
      final double effectiveStrength =
          (strength * widget.refractionStrength).clamp(0.0, 1.0);
      backdropFilter = LiquidGlassShader.buildShaderFilter(
        shader: _shader!,
        radius: widget.radius,
        devicePixelRatio: dpr,
        isDark: isDark,
        intensity: effectiveStrength,
      );
      // 着色器已完成自适应对比度黑曜石/水晶底色混合，仅叠加极轻斜向镜面光泽
      veilColor = Colors.transparent;
      surfaceGlaze = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.48, 1.0],
        colors: isDark
            ? <Color>[
                Colors.white.withValues(alpha: 0.085 * strength),
                Colors.transparent,
                Colors.white.withValues(alpha: 0.032 * strength),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.24 * strength),
                Colors.transparent,
                Colors.white.withValues(alpha: 0.10 * strength),
              ],
      );
    } else {
      final double effectiveBlur =
          (1.8 + (widget.blurSigma.clamp(4.0, 20.0) - 1.8) * strength).clamp(
            1.8,
            18.0,
          );
      backdropFilter = LiquidGlassShader.buildVibrantBlurFilter(
        blurSigma: effectiveBlur,
        saturation: isDark ? (1.12 + 0.58 * strength) : (1.08 + 0.34 * strength),
        brightness: isDark ? (0.84 + 0.10 * strength) : 1.0,
      );
      veilColor = isDark
          ? Color.fromRGBO(28, 28, 34, (0.88 - 0.56 * strength).clamp(0.24, 0.88))
          : Color.fromRGBO(
              248,
              250,
              253,
              (0.92 - 0.48 * strength).clamp(0.38, 0.92),
            );
      surfaceGlaze = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.50, 1.0],
        colors: isDark
            ? <Color>[
                Colors.white.withValues(alpha: 0.10 * strength),
                Colors.transparent,
                Colors.white.withValues(alpha: 0.04 * strength),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.36 * strength),
                Colors.transparent,
                Colors.white.withValues(alpha: 0.14 * strength),
              ],
      );
    }

    // 固定 Element 树层级：opaque / shader / vibrant-blur 三态间绝不重建子节点状态
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: corners, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: BackdropFilter(
          enabled: !opaque,
          filter: backdropFilter,
          child: ColoredBox(
            color: veilColor,
            child: CustomPaint(
              foregroundPainter: SpecularRimPainter(
                radius: widget.radius,
                strength: widget.rimStrength,
                lightMode: !isDark,
                opaque: opaque,
                opaqueBorderColor: isDark
                    ? Colors.white.withValues(alpha: 0.24)
                    : gemi.glassBorder,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: surfaceGlaze,
                  borderRadius: corners,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 液态玻璃双层矢量镜面高光棱边绘制器：
/// - 外沿 `1.05px` 锐利发丝高光（左上主光源受光 + 右下二次反射回光）；
/// - 内沿 `1.1px` 玻璃厚度折射光带（顶部清透亮边，呈现立体切面质感）；
/// - 避免在片元着色器内绘制发虚发光宽边，保持玻璃边缘如切割水晶般锐利。
class SpecularRimPainter extends CustomPainter {
  const SpecularRimPainter({
    required this.radius,
    this.strength = 1.0,
    this.lightMode = false,
    this.opaque = false,
    this.opaqueBorderColor,
  });

  final double radius;
  final double strength;
  final bool lightMode;
  final bool opaque;
  final Color? opaqueBorderColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Rect bounds = Offset.zero & size;
    final double clampedRadius = radius.clamp(0.0, size.shortestSide * 0.5);
    final RRect outer = RRect.fromRectAndRadius(
      bounds.deflate(0.5),
      Radius.circular(clampedRadius),
    );

    if (opaque) {
      final Paint borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..isAntiAlias = true
        ..color =
            opaqueBorderColor ??
            (lightMode
                ? Colors.black.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.28));
      canvas.drawRRect(outer, borderPaint);
      return;
    }

    final double s = strength.clamp(0.0, 1.4);
    final Paint outerRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.30, 0.68, 1.0],
        colors: lightMode
            ? <Color>[
                Colors.white.withValues(alpha: (0.86 * s).clamp(0.0, 1.0)),
                Colors.black.withValues(alpha: (0.08 * s).clamp(0.0, 0.25)),
                Colors.black.withValues(alpha: (0.12 * s).clamp(0.0, 0.28)),
                Colors.white.withValues(alpha: (0.66 * s).clamp(0.0, 1.0)),
              ]
            : <Color>[
                Colors.white.withValues(alpha: (0.56 * s).clamp(0.0, 1.0)),
                Colors.white.withValues(alpha: (0.16 * s).clamp(0.0, 1.0)),
                Colors.white.withValues(alpha: (0.06 * s).clamp(0.0, 1.0)),
                Colors.white.withValues(alpha: (0.24 * s).clamp(0.0, 1.0)),
              ],
      ).createShader(bounds);
    canvas.drawRRect(outer, outerRim);

    final RRect inner = RRect.fromRectAndRadius(
      bounds.deflate(1.5),
      Radius.circular((clampedRadius - 1.0).clamp(0.0, clampedRadius)),
    );
    final Paint innerGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.46, 1.0],
        colors: lightMode
            ? <Color>[
                Colors.white.withValues(alpha: (0.72 * s).clamp(0.0, 1.0)),
                Colors.white.withValues(alpha: 0.0),
                Colors.black.withValues(alpha: (0.04 * s).clamp(0.0, 0.16)),
              ]
            : <Color>[
                Colors.white.withValues(alpha: (0.26 * s).clamp(0.0, 1.0)),
                Colors.white.withValues(alpha: 0.0),
                Colors.white.withValues(alpha: (0.08 * s).clamp(0.0, 1.0)),
              ],
      ).createShader(bounds);
    canvas.drawRRect(inner, innerGlow);
  }

  @override
  bool shouldRepaint(covariant SpecularRimPainter oldDelegate) {
    return oldDelegate.radius != radius ||
        oldDelegate.strength != strength ||
        oldDelegate.lightMode != lightMode ||
        oldDelegate.opaque != opaque ||
        oldDelegate.opaqueBorderColor != opaqueBorderColor;
  }
}
