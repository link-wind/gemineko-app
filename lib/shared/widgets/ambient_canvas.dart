/// 极简纯净中性背景画布：彻底去除整屏彩色装饰光斑与噪点颗粒，让影视/番剧/漫画海报成为视觉主角。
///
/// - 曜石深色：`#09090B`；晨雾浅色：`#F5F5F7`；跟随系统随平台亮度即时切换；
/// - `OLED 纯黑` 严格单帧直达纯粹 `#000000`，零渐变、零滤镜、零额外重绘层；
/// - 作品内容光影仅由发现页全出血 Hero 与详情页顶部的 `CoverAmbientBackdrop` 驱动。
library;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// 顶层主壳与设置预览共用的纯净底布容器。
///
/// `child` 始终位于底布之上，外观模式切换时绝不重建页面 Element 与 State。
class GemiAmbientBackground extends StatelessWidget {
  const GemiAmbientBackground({
    super.key,
    required this.config,
    required this.child,
    this.compact = false,
  });

  final GemiNekoThemeConfig config;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isOled =
        config.surfaceMode == GemiNekoSurfaceMode.oledBlack || gemi.isOled;

    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              key: ValueKey<String>(isOled ? 'ambient-oled' : 'ambient-clean'),
              color: isOled ? const Color(0xFF000000) : gemi.canvas,
            ),
          ),
        ),
        child,
      ],
    );
  }
}
