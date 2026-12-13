import 'package:material_ui/material_ui.dart';

/// GemiNeko 品牌色彩与明暗双主题定义（与 Web 端三频道识别色一致）。
class GemiNekoTheme {
  GemiNekoTheme._();

  static const Color animeCyan = Color(0xFF00A8E8);
  static const Color cinemaCrimson = Color(0xFFE11D48);
  static const Color mangaRose = Color(0xFFF43F5E);

  static ThemeData light({Color seed = cinemaCrimson}) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF6F7FB),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
    );
  }

  static ThemeData dark({Color seed = cinemaCrimson}) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF0F1117),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF171A23),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
    );
  }
}
