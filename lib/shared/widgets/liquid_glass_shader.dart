import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// 液态玻璃 GPU FragmentShader 与光学鲜活模糊滤镜管理器。
///
/// - 在支持 Impeller 着色器滤镜的运行环境（macOS Metal / Android Vulkan & GLES）中，
///   使用 `shaders/liquid_glass.frag` 实现真实凸面折射倒角、RGB 边缘色散与自适应对比度材质；
/// - 在测试环境、非 Impeller 后端或低强度档位中，自动提供基于色彩饱和度矩阵组合的高通透
///   光学模糊滤镜（避免传统高斯模糊发灰发闷）。
class LiquidGlassShader {
  LiquidGlassShader._();

  static const String assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loading;

  static ui.FragmentProgram? get program => _program;

  static bool get isReady =>
      ui.ImageFilter.isShaderFilterSupported && _program != null;

  /// 应用启动时异步预热编译好的着色器程序。
  static Future<ui.FragmentProgram?> warmUp() {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return Future<ui.FragmentProgram?>.value(null);
    }
    if (_program != null) {
      return Future<ui.FragmentProgram?>.value(_program);
    }
    return _loading ??= ui.FragmentProgram.fromAsset(assetPath).then(
      (ui.FragmentProgram loaded) {
        _program = loaded;
        return loaded;
      },
      onError: (_) => null,
    );
  }

  /// 为单个 `GlassPanel` 状态实例分配可复用着色器（由调用方在 `dispose()` 中释放）。
  static ui.FragmentShader? instantiate() {
    if (!ui.ImageFilter.isShaderFilterSupported) return null;
    return _program?.fragmentShader();
  }

  /// 向已持有的 `FragmentShader` 写入当前帧光学参数并构造 `ImageFilter.shader`。
  static ui.ImageFilter buildShaderFilter({
    required ui.FragmentShader shader,
    required double radius,
    required double devicePixelRatio,
    required bool isDark,
    required double intensity,
  }) {
    // indices 0, 1 为引擎自动注入的 uSize (vec2)
    shader
      ..setFloat(2, radius)
      ..setFloat(3, devicePixelRatio.clamp(1.0, 4.0))
      ..setFloat(4, isDark ? 1.0 : 0.0)
      ..setFloat(5, intensity.clamp(0.0, 1.0));
    return ui.ImageFilter.shader(
      shader,
      filterQuality: FilterQuality.medium,
    );
  }

  /// 构造色彩鲜活（Vibrancy）光学模糊滤镜：
  /// 在低半径模糊后叠加饱和度与亮度矩阵，使透过玻璃的画面保持通透鲜活而不发灰。
  static ui.ImageFilter buildVibrantBlurFilter({
    required double blurSigma,
    required double saturation,
    required double brightness,
    TileMode tileMode = TileMode.mirror,
  }) {
    final List<double> matrix = _saturationMatrix(saturation);
    for (int i = 0; i < 15; i++) {
      matrix[i] *= brightness;
    }
    return ui.ImageFilter.compose(
      outer: ui.ColorFilter.matrix(matrix),
      inner: ui.ImageFilter.blur(
        sigmaX: blurSigma,
        sigmaY: blurSigma,
        tileMode: tileMode,
      ),
    );
  }

  static List<double> _saturationMatrix(double s) {
    const double lr = 0.2126;
    const double lg = 0.7152;
    const double lb = 0.0722;
    final double ir = (1.0 - s) * lr;
    final double ig = (1.0 - s) * lg;
    final double ib = (1.0 - s) * lb;
    return <double>[
      ir + s, ig, ib, 0, 0, //
      ir, ig + s, ib, 0, 0, //
      ir, ig, ib + s, 0, 0, //
      0, 0, 0, 1, 0, //
    ];
  }
}
