import 'package:flutter/animation.dart';

/// Material 3 Expressive 弹簧物理参数与动效节奏令牌。
class GemiNekoMotion {
  GemiNekoMotion._();

  /// 快速空间弹簧：用于微按钮按压、收藏形变、护盾微开关。
  static final SpringDescription fastSpatial = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 800.0,
    ratio: 0.65,
  );

  /// 标准空间弹簧：用于底栏滑块、搜索栏形变展开、底部抽屉。
  static final SpringDescription defaultSpatial =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 380.0,
    ratio: 0.80,
  );

  /// 标准过冲缓动曲线（用于隐式动画容器）。
  static const Curve springOvershoot = Cubic(0.34, 1.48, 0.64, 1.0);

  /// 柔和减速曲线（用于淡入、波纹扩散与氛围光过渡）。
  static const Curve smoothOut = Cubic(0.22, 1.0, 0.36, 1.0);

  static const Duration fast = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 360);
  static const Duration themeWave = Duration(milliseconds: 560);
}
