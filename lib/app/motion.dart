import 'package:flutter/widgets.dart';

/// Material 3 Expressive 弹簧物理参数与动效节奏令牌。
class GemiNekoMotion {
  GemiNekoMotion._();

  /// 快速空间弹簧：用于微按钮按压回弹、收藏形变、护盾微开关。
  static final SpringDescription fastSpatial =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 800.0,
        ratio: 0.68,
      );

  /// 标准空间弹簧：用于底栏液态滑块、搜索栏形变展开、底部抽屉。
  static final SpringDescription defaultSpatial =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 380.0,
        ratio: 0.80,
      );

  /// 紧凑止动弹簧：用于底岛收拢/展开、面板切换。
  static final SpringDescription expressiveDetent =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 520.0,
        ratio: 0.76,
      );

  /// 弹簧收敛容差：避免亚像素尾部空转帧，保持 120Hz 顺滑且省电。
  static const Tolerance springTolerance = Tolerance(
    distance: 0.002,
    velocity: 0.01,
  );

  /// 标准过冲缓动曲线（用于隐式动画容器）。
  static const Curve springOvershoot = Cubic(0.34, 1.48, 0.64, 1.0);

  /// 柔和减速曲线（用于淡入、波纹扩散与氛围光过渡）。
  static const Curve smoothOut = Cubic(0.22, 1.0, 0.36, 1.0);

  static const Duration fast = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 360);
  static const Duration themeWave = Duration(milliseconds: 560);

  /// 读取系统无障碍「减少动态效果」设置。
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// 在减少动态效果开启时将动效时长收敛为零。
  static Duration resolve(BuildContext context, Duration normal) =>
      reduced(context) ? Duration.zero : normal;
}
