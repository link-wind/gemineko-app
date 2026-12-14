import 'package:material_ui/material_ui.dart';

/// 应用内容频道枚举（保留三频道识别色体系，支持按需与全局主题联动）。
enum GemiNekoChannel {
  cinema('影视', Color(0xFFF43F5E)),
  anime('番剧', Color(0xFF00B4F0)),
  manga('漫画', Color(0xFFF5A623));

  const GemiNekoChannel(this.label, this.accentColor);

  final String label;
  final Color accentColor;
}

/// 三种画布基底风格：染色暗黑（默认）、OLED 纯黑、杂志浅色。
enum GemiNekoSurfaceMode {
  tintedDark('染色暗黑'),
  oledBlack('OLED 纯黑'),
  magazineLight('杂志浅色');

  const GemiNekoSurfaceMode(this.label);

  final String label;

  bool get isDark => this != GemiNekoSurfaceMode.magazineLight;
}

/// 情绪主题色预设（包含主色、暗色微染底布、浅色纸感底布与顶部氛围光）。
class GemiNekoMoodPreset {
  const GemiNekoMoodPreset({
    required this.id,
    required this.name,
    required this.seedColor,
    required this.tintedDarkCanvas,
    required this.lightCanvas,
    required this.ambientGlow,
    this.isMonochrome = false,
  });

  final String id;
  final String name;
  final Color seedColor;
  final Color tintedDarkCanvas;
  final Color lightCanvas;
  final Color ambientGlow;
  final bool isMonochrome;
}

/// 不可变主题配置模型，后续 M1 可直接序列化落库 Drift `app_settings`。
class GemiNekoThemeConfig {
  const GemiNekoThemeConfig({
    this.presetId = 'cyan',
    this.customColorValue,
    this.surfaceMode = GemiNekoSurfaceMode.tintedDark,
    this.followChannelAccent = false,
    this.coverAmbientEnabled = true,
    this.reducedTransparency = false,
    this.glassIntensity = 0.85,
  });

  final String presetId;
  final int? customColorValue;
  final GemiNekoSurfaceMode surfaceMode;
  final bool followChannelAccent;
  final bool coverAmbientEnabled;
  final bool reducedTransparency;
  final double glassIntensity;

  bool get isCustomColor => presetId == 'custom' && customColorValue != null;

  GemiNekoMoodPreset get preset => GemiNekoTheme.presetById(presetId);

  Color effectiveSeedColor({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.accentColor;
    }
    if (isCustomColor) {
      return Color(customColorValue!);
    }
    return preset.seedColor;
  }

  String activeColorName({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return '${activeChannel.label}随动';
    }
    if (isCustomColor) {
      return '自定义';
    }
    return preset.name;
  }

  Color effectiveCanvasColor({GemiNekoChannel? activeChannel}) {
    if (surfaceMode == GemiNekoSurfaceMode.oledBlack) {
      return const Color(0xFF000000);
    }
    if (surfaceMode == GemiNekoSurfaceMode.magazineLight) {
      if (isCustomColor) return const Color(0xFFF6F6F4);
      return preset.lightCanvas;
    }
    // 染色暗黑：向深炭黑底布注入约 3.5% 当前主题色相微染
    if (followChannelAccent && activeChannel != null) {
      return _tintDarkBase(activeChannel.accentColor);
    }
    if (isCustomColor) {
      return _tintDarkBase(Color(customColorValue!));
    }
    return preset.tintedDarkCanvas;
  }

  Color effectiveAmbientColor({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.accentColor.withValues(alpha: 0.34);
    }
    if (isCustomColor) {
      return Color(customColorValue!).withValues(alpha: 0.34);
    }
    return preset.ambientGlow;
  }

  GemiNekoThemeConfig copyWith({
    String? presetId,
    int? customColorValue,
    bool clearCustomColor = false,
    GemiNekoSurfaceMode? surfaceMode,
    bool? followChannelAccent,
    bool? coverAmbientEnabled,
    bool? reducedTransparency,
    double? glassIntensity,
  }) {
    return GemiNekoThemeConfig(
      presetId: presetId ?? this.presetId,
      customColorValue:
          clearCustomColor ? null : (customColorValue ?? this.customColorValue),
      surfaceMode: surfaceMode ?? this.surfaceMode,
      followChannelAccent: followChannelAccent ?? this.followChannelAccent,
      coverAmbientEnabled: coverAmbientEnabled ?? this.coverAmbientEnabled,
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      glassIntensity:
          (glassIntensity ?? this.glassIntensity).clamp(0.0, 1.0).toDouble(),
    );
  }

  static Color _tintDarkBase(Color accent) {
    const Color base = Color(0xFF0B0E14);
    return Color.lerp(base, accent, 0.045) ?? base;
  }

  @override
  bool operator ==(Object other) {
    return other is GemiNekoThemeConfig &&
        other.presetId == presetId &&
        other.customColorValue == customColorValue &&
        other.surfaceMode == surfaceMode &&
        other.followChannelAccent == followChannelAccent &&
        other.coverAmbientEnabled == coverAmbientEnabled &&
        other.reducedTransparency == reducedTransparency &&
        other.glassIntensity == glassIntensity;
  }

  @override
  int get hashCode => Object.hash(
        presetId,
        customColorValue,
        surfaceMode,
        followChannelAccent,
        coverAmbientEnabled,
        reducedTransparency,
        glassIntensity,
      );
}

/// 自定义语义色彩扩展（支持主题切换时平滑插值 lerp）。
class GemiNekoSemanticColors extends ThemeExtension<GemiNekoSemanticColors> {
  const GemiNekoSemanticColors({
    required this.canvas,
    required this.subtleSurface,
    required this.elevatedSurface,
    required this.glassSurface,
    required this.glassBorder,
    required this.glassHighlight,
    required this.reducedTransparency,
    required this.glassIntensity,
    required this.ambientGlow,
    required this.accent,
    required this.readableAccent,
    required this.accentForeground,
    required this.accentSoft,
    required this.adShieldSuccess,
    required this.adFallbackWarn,
  });

  final Color canvas;
  final Color subtleSurface;
  final Color elevatedSurface;
  final Color glassSurface;
  final Color glassBorder;
  final Color glassHighlight;
  final bool reducedTransparency;
  final double glassIntensity;
  final Color ambientGlow;
  final Color accent;
  final Color readableAccent;
  final Color accentForeground;
  final Color accentSoft;
  final Color adShieldSuccess;
  final Color adFallbackWarn;

  @override
  GemiNekoSemanticColors copyWith({
    Color? canvas,
    Color? subtleSurface,
    Color? elevatedSurface,
    Color? glassSurface,
    Color? glassBorder,
    Color? glassHighlight,
    bool? reducedTransparency,
    double? glassIntensity,
    Color? ambientGlow,
    Color? accent,
    Color? readableAccent,
    Color? accentForeground,
    Color? accentSoft,
    Color? adShieldSuccess,
    Color? adFallbackWarn,
  }) {
    return GemiNekoSemanticColors(
      canvas: canvas ?? this.canvas,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      glassSurface: glassSurface ?? this.glassSurface,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      glassIntensity: glassIntensity ?? this.glassIntensity,
      ambientGlow: ambientGlow ?? this.ambientGlow,
      accent: accent ?? this.accent,
      readableAccent: readableAccent ?? this.readableAccent,
      accentForeground: accentForeground ?? this.accentForeground,
      accentSoft: accentSoft ?? this.accentSoft,
      adShieldSuccess: adShieldSuccess ?? this.adShieldSuccess,
      adFallbackWarn: adFallbackWarn ?? this.adFallbackWarn,
    );
  }

  @override
  GemiNekoSemanticColors lerp(
    covariant ThemeExtension<GemiNekoSemanticColors>? other,
    double t,
  ) {
    if (other is! GemiNekoSemanticColors) return this;
    return GemiNekoSemanticColors(
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      subtleSurface:
          Color.lerp(subtleSurface, other.subtleSurface, t) ?? subtleSurface,
      elevatedSurface: Color.lerp(elevatedSurface, other.elevatedSurface, t) ??
          elevatedSurface,
      glassSurface:
          Color.lerp(glassSurface, other.glassSurface, t) ?? glassSurface,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      glassHighlight:
          Color.lerp(glassHighlight, other.glassHighlight, t) ?? glassHighlight,
      reducedTransparency:
          t < 0.5 ? reducedTransparency : other.reducedTransparency,
      glassIntensity:
          glassIntensity + (other.glassIntensity - glassIntensity) * t,
      ambientGlow: Color.lerp(ambientGlow, other.ambientGlow, t) ?? ambientGlow,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      readableAccent:
          Color.lerp(readableAccent, other.readableAccent, t) ?? readableAccent,
      accentForeground:
          Color.lerp(accentForeground, other.accentForeground, t) ??
              accentForeground,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      adShieldSuccess: Color.lerp(adShieldSuccess, other.adShieldSuccess, t) ??
          adShieldSuccess,
      adFallbackWarn:
          Color.lerp(adFallbackWarn, other.adFallbackWarn, t) ?? adFallbackWarn,
    );
  }
}

/// GemiNeko 多主题情绪色彩与 Material 3 主题构建器。
class GemiNekoTheme {
  GemiNekoTheme._();

  static const Color animeCyan = Color(0xFF00B4F0);
  static const Color cinemaCrimson = Color(0xFFF43F5E);
  static const Color mangaRose = Color(0xFFFB6F92);

  static const List<GemiNekoMoodPreset> moodPresets = <GemiNekoMoodPreset>[
    GemiNekoMoodPreset(
      id: 'cyan',
      name: '海盐青',
      seedColor: Color(0xFF00B4F0),
      tintedDarkCanvas: Color(0xFF09111A),
      lightCanvas: Color(0xFFF3F7FA),
      ambientGlow: Color(0xFF0D3B54),
    ),
    GemiNekoMoodPreset(
      id: 'crimson',
      name: '银幕红',
      seedColor: Color(0xFFF43F5E),
      tintedDarkCanvas: Color(0xFF160B0F),
      lightCanvas: Color(0xFFFAF4F5),
      ambientGlow: Color(0xFF4C1121),
    ),
    GemiNekoMoodPreset(
      id: 'violet',
      name: '极光紫',
      seedColor: Color(0xFF9B7BFF),
      tintedDarkCanvas: Color(0xFF100C1A),
      lightCanvas: Color(0xFFF6F4FB),
      ambientGlow: Color(0xFF321B5C),
    ),
    GemiNekoMoodPreset(
      id: 'emerald',
      name: '森雾绿',
      seedColor: Color(0xFF10D492),
      tintedDarkCanvas: Color(0xFF081410),
      lightCanvas: Color(0xFFF2F9F6),
      ambientGlow: Color(0xFF0B4232),
    ),
    GemiNekoMoodPreset(
      id: 'amber',
      name: '胶片琥',
      seedColor: Color(0xFFF5A623),
      tintedDarkCanvas: Color(0xFF151008),
      lightCanvas: Color(0xFFFBF7F0),
      ambientGlow: Color(0xFF4D2F09),
    ),
    GemiNekoMoodPreset(
      id: 'sakura',
      name: '樱桃粉',
      seedColor: Color(0xFFFB6F92),
      tintedDarkCanvas: Color(0xFF170D12),
      lightCanvas: Color(0xFFFCF4F7),
      ambientGlow: Color(0xFF4F1830),
    ),
    GemiNekoMoodPreset(
      id: 'lime',
      name: '赛博柠',
      seedColor: Color(0xFFB4F02E),
      tintedDarkCanvas: Color(0xFF0E1309),
      lightCanvas: Color(0xFFF6F9F0),
      ambientGlow: Color(0xFF2D400C),
    ),
    GemiNekoMoodPreset(
      id: 'mono',
      name: '极简银',
      seedColor: Color(0xFF94A3B8),
      tintedDarkCanvas: Color(0xFF0D0E11),
      lightCanvas: Color(0xFFF5F5F5),
      ambientGlow: Color(0xFF262B36),
      isMonochrome: true,
    ),
  ];

  static GemiNekoMoodPreset presetById(String id) {
    for (final GemiNekoMoodPreset preset in moodPresets) {
      if (preset.id == id) return preset;
    }
    return moodPresets.first;
  }

  /// 计算两个颜色之间的 WCAG 2.1 对比度（1.0 ~ 21.0）。
  static double contrastRatio(Color a, Color b) {
    final double la = a.computeLuminance();
    final double lb = b.computeLuminance();
    final double lighter = la >= lb ? la : lb;
    final double darker = la >= lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// 计算高对比前景色：优先从深墨色与纯白中择优，遇到临界中灰时自动用纯黑兜底，
  /// 数学上保证任意 24-bit 背景色均满足 WCAG ≥ 4.5:1。
  static Color contrastForeground(Color background) {
    const Color darkInk = Color(0xFF0A0F18);
    const Color pureBlack = Color(0xFF000000);
    const Color white = Color(0xFFFFFFFF);
    final double darkContrast = contrastRatio(background, darkInk);
    final double whiteContrast = contrastRatio(background, white);
    if (darkContrast >= whiteContrast && darkContrast >= 4.5) {
      return darkInk;
    }
    if (whiteContrast >= 4.5) {
      return white;
    }
    final double blackContrast = contrastRatio(background, pureBlack);
    return blackContrast >= whiteContrast ? pureBlack : white;
  }

  /// 计算液态玻璃内透明选区透镜上的高亮主题前景色（图标与文字）：
  /// 保持用户所选情绪色相，同时在暗色黑曜石玻璃透镜（最坏背景 `#383842`）与
  /// 浅色水晶玻璃透镜（最坏背景 `#E0E3EB`）上均保证 WCAG ≥ 4.5:1 可读性。
  static Color glassActiveAccent(Color accent, {required bool isDark}) {
    final Color worstLensBg =
        isDark ? const Color(0xFF383842) : const Color(0xFFE0E3EB);
    if (contrastRatio(accent, worstLensBg) >= 4.5) {
      return accent;
    }
    final Color target = isDark ? Colors.white : const Color(0xFF0A0F18);
    double lo = 0.0;
    double hi = 1.0;
    for (int i = 0; i < 12; i++) {
      final double mid = (lo + hi) * 0.5;
      final Color candidate = Color.lerp(accent, target, mid) ?? target;
      if (contrastRatio(candidate, worstLensBg) >= 4.5) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return Color.lerp(accent, target, hi) ?? target;
  }

  /// 计算液态玻璃选中胶囊顶端高光色：在保持前景色 ≥ 4.5:1 对比度前提下注入光泽，
  /// 若提亮会破坏对比度（如临界中灰 `#767676` 配白字）则自动收敛至纯色保证可读性。
  static Color liquidPillTopColor(Color accent, Color foreground) {
    for (final double blend in const <double>[0.14, 0.08, 0.04]) {
      final Color candidate = Color.lerp(accent, Colors.white, blend) ?? accent;
      if (contrastRatio(candidate, foreground) >= 4.5) {
        return candidate;
      }
    }
    return accent;
  }

  /// 兼容旧调用的快捷方法。
  static ThemeData light({Color seed = animeCyan}) {
    return build(
      GemiNekoThemeConfig(
        presetId: 'custom',
        customColorValue: seed.toARGB32(),
        surfaceMode: GemiNekoSurfaceMode.magazineLight,
      ),
    );
  }

  /// 兼容旧调用的快捷方法。
  static ThemeData dark({Color seed = animeCyan}) {
    return build(
      GemiNekoThemeConfig(
        presetId: 'custom',
        customColorValue: seed.toARGB32(),
        surfaceMode: GemiNekoSurfaceMode.tintedDark,
      ),
    );
  }

  static ThemeData build(
    GemiNekoThemeConfig config, {
    GemiNekoChannel? activeChannel,
  }) {
    final bool isDark = config.surfaceMode.isDark;
    final bool isOled = config.surfaceMode == GemiNekoSurfaceMode.oledBlack;
    final Color seed = config.effectiveSeedColor(activeChannel: activeChannel);
    final Color canvas =
        config.effectiveCanvasColor(activeChannel: activeChannel);
    final Color accentFg = contrastForeground(seed);

    final bool useNeutralScheme =
        !config.followChannelAccent && !config.isCustomColor && config.preset.isMonochrome;

    final ColorScheme baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: isDark ? Brightness.dark : Brightness.light,
      dynamicSchemeVariant: useNeutralScheme
          ? DynamicSchemeVariant.neutral
          : DynamicSchemeVariant.tonalSpot,
    );

    final Color elevatedSurface = isOled
        ? const Color(0xFF10131A)
        : isDark
            ? Color.lerp(canvas, const Color(0xFFFFFFFF), 0.065)!
            : const Color(0xFFFFFFFF);

    final Color subtleSurface = isOled
        ? const Color(0xFF13161F)
        : isDark
            ? const Color(0xFFFFFFFF).withValues(alpha: 0.068)
            : const Color(0xFF121620).withValues(alpha: 0.055);

    final Color glassSurface = config.reducedTransparency
        ? elevatedSurface
        : isOled
            ? const Color(0xFF10131C).withValues(alpha: 0.72)
            : isDark
                ? Color.lerp(canvas, const Color(0xFF1E293B), 0.58)!
                    .withValues(alpha: 0.56)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.68);

    final Color glassBorder = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: 0.22)
        : const Color(0xFF0F172A).withValues(alpha: 0.11);

    final Color glassHighlight = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: 0.34)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.92);

    bool readableOnSurfaces(Color candidate) =>
        contrastRatio(candidate, canvas) >= 4.5 &&
        contrastRatio(candidate, elevatedSurface) >= 4.5;

    final Color readableAccent = readableOnSurfaces(seed)
        ? seed
        : (readableOnSurfaces(baseScheme.primary)
            ? baseScheme.primary
            : baseScheme.onSurface);

    final ColorScheme scheme = baseScheme.copyWith(
      primary: seed,
      onPrimary: accentFg,
      surface: canvas,
      surfaceContainerHighest: elevatedSurface,
    );

    final GemiNekoSemanticColors semantic = GemiNekoSemanticColors(
      canvas: canvas,
      subtleSurface: subtleSurface,
      elevatedSurface: elevatedSurface,
      glassSurface: glassSurface,
      glassBorder: glassBorder,
      glassHighlight: glassHighlight,
      reducedTransparency: config.reducedTransparency,
      glassIntensity: config.glassIntensity.clamp(0.0, 1.0).toDouble(),
      ambientGlow: config.effectiveAmbientColor(activeChannel: activeChannel),
      accent: seed,
      readableAccent: readableAccent,
      accentForeground: accentFg,
      accentSoft: seed.withValues(alpha: isDark ? 0.20 : 0.15),
      adShieldSuccess:
          isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
      adFallbackWarn:
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
    );

    final TextTheme baseText =
        (isDark ? ThemeData.dark() : ThemeData.light()).textTheme;
    final TextTheme textTheme = baseText.copyWith(
      headlineMedium: baseText.headlineMedium?.copyWith(
        fontSize: 26,
        height: 1.24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontSize: 21,
        height: 1.28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 18,
        height: 1.32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 15.5,
        height: 1.35,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
      ),
      titleSmall: baseText.titleSmall?.copyWith(
        fontSize: 13.5,
        height: 1.35,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(fontSize: 15, height: 1.5),
      bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 14, height: 1.48),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12.5,
        height: 1.4,
        color: scheme.onSurface.withValues(alpha: isDark ? 0.68 : 0.62),
      ),
      labelLarge: baseText.labelLarge?.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
      labelMedium: baseText.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );

    final OutlineInputBorder restingInputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(
        color: glassBorder.withValues(alpha: isDark ? 0.55 : 0.72),
        width: 0.9,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: scheme.onSurface,
      ),
      dividerTheme: DividerThemeData(
        color: glassBorder.withValues(alpha: 0.6),
        thickness: 0.6,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: glassBorder.withValues(alpha: 0.75)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: glassBorder.withValues(alpha: 0.65), width: 0.8),
        backgroundColor: subtleSurface,
        selectedColor: seed.withValues(alpha: isDark ? 0.24 : 0.16),
        labelStyle: textTheme.labelMedium,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: readableAccent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: readableAccent,
          side: BorderSide(color: glassBorder.withValues(alpha: 0.9)),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: readableAccent,
        selectionHandleColor: readableAccent,
        selectionColor: readableAccent.withValues(alpha: 0.24),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtleSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: restingInputBorder,
        enabledBorder: restingInputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: readableAccent, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error, width: 1.6),
        ),
        floatingLabelStyle: TextStyle(color: readableAccent),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: elevatedSurface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: glassBorder.withValues(alpha: 0.75)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: seed,
          foregroundColor: accentFg,
          side: !isDark && contrastRatio(seed, canvas) < 2.2
              ? BorderSide(color: glassBorder, width: 1.2)
              : BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[semantic],
    );
  }
}

extension GemiNekoThemeX on BuildContext {
  GemiNekoSemanticColors get gemiColors {
    final GemiNekoSemanticColors? ext =
        Theme.of(this).extension<GemiNekoSemanticColors>();
    assert(ext != null, 'GemiNekoSemanticColors extension missing on Theme');
    return ext!;
  }
}
