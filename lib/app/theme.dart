import 'package:material_ui/material_ui.dart';

/// 应用内容频道枚举（保留三频道识别色与伴生氛围光，支持按需与全局主题联动）。
enum GemiNekoChannel {
  cinema('影视', Color(0xFFF0526E), Color(0xFFA855F7)),
  anime('番剧', Color(0xFF38BDF8), Color(0xFF6366F1)),
  manga('漫画', Color(0xFFF2AA3A), Color(0xFFFB7185));

  const GemiNekoChannel(this.label, this.accentColor, this.secondaryGlow);

  final String label;
  final Color accentColor;
  final Color secondaryGlow;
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

/// 纯代码氛围背景风格（零外图、零常驻逐帧动画消耗；OLED 纯黑下严格禁用彩色光斑）。
enum GemiNekoBackgroundStyle {
  aurora('极光柔光'),
  beam('放映光束'),
  minimal('纯净');

  const GemiNekoBackgroundStyle(this.label);

  final String label;
}

/// 情绪主题色预设（包含主色、和谐伴生光、暗色微染底布、浅色纸感底布与顶部氛围锚色）。
class GemiNekoMoodPreset {
  const GemiNekoMoodPreset({
    required this.id,
    required this.name,
    required this.seedColor,
    required this.secondaryGlow,
    required this.tintedDarkCanvas,
    required this.lightCanvas,
    required this.ambientGlow,
    this.isMonochrome = false,
  });

  final String id;
  final String name;
  final Color seedColor;
  final Color secondaryGlow;
  final Color tintedDarkCanvas;
  final Color lightCanvas;
  final Color ambientGlow;
  final bool isMonochrome;
}

/// 不可变主题配置模型，直接序列化落库 Drift `app_settings` 与 JSON v1 备份。
class GemiNekoThemeConfig {
  const GemiNekoThemeConfig({
    this.presetId = 'cyan',
    this.customColorValue,
    this.surfaceMode = GemiNekoSurfaceMode.tintedDark,
    this.backgroundStyle = GemiNekoBackgroundStyle.aurora,
    this.followChannelAccent = false,
    this.coverAmbientEnabled = true,
    this.reducedTransparency = false,
    this.glassIntensity = 0.85,
  });

  final String presetId;
  final int? customColorValue;
  final GemiNekoSurfaceMode surfaceMode;
  final GemiNekoBackgroundStyle backgroundStyle;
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
      if (followChannelAccent && activeChannel != null) {
        return _tintLightBase(activeChannel.accentColor);
      }
      if (isCustomColor) {
        return _tintLightBase(Color(customColorValue!));
      }
      return preset.lightCanvas;
    }
    // 染色暗黑：向深炭黑底布注入约 4% 当前主题色相微染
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
      return activeChannel.accentColor.withValues(alpha: 0.36);
    }
    if (isCustomColor) {
      return Color(customColorValue!).withValues(alpha: 0.36);
    }
    return preset.ambientGlow;
  }

  Color effectiveSecondaryGlowColor({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.secondaryGlow;
    }
    if (isCustomColor) {
      return GemiNekoTheme.companionGlow(Color(customColorValue!));
    }
    return preset.secondaryGlow;
  }

  GemiNekoThemeConfig copyWith({
    String? presetId,
    int? customColorValue,
    bool clearCustomColor = false,
    GemiNekoSurfaceMode? surfaceMode,
    GemiNekoBackgroundStyle? backgroundStyle,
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
      backgroundStyle: backgroundStyle ?? this.backgroundStyle,
      followChannelAccent: followChannelAccent ?? this.followChannelAccent,
      coverAmbientEnabled: coverAmbientEnabled ?? this.coverAmbientEnabled,
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      glassIntensity:
          (glassIntensity ?? this.glassIntensity).clamp(0.0, 1.0).toDouble(),
    );
  }

  static Color _tintDarkBase(Color accent) {
    const Color base = Color(0xFF0B0E15);
    return Color.lerp(base, accent, 0.042) ?? base;
  }

  static Color _tintLightBase(Color accent) {
    const Color base = Color(0xFFF2F3F6);
    return Color.lerp(base, accent, 0.032) ?? base;
  }

  @override
  bool operator ==(Object other) {
    return other is GemiNekoThemeConfig &&
        other.presetId == presetId &&
        other.customColorValue == customColorValue &&
        other.surfaceMode == surfaceMode &&
        other.backgroundStyle == backgroundStyle &&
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
        backgroundStyle,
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
    required this.surfaceTint,
    required this.glassSurface,
    required this.glassBorder,
    required this.glassHighlight,
    required this.isOled,
    required this.reducedTransparency,
    required this.glassIntensity,
    required this.ambientGlow,
    required this.secondaryGlow,
    required this.mutedText,
    required this.accent,
    required this.readableAccent,
    required this.controlAccent,
    required this.accentForeground,
    required this.accentSoft,
    required this.adShieldSuccess,
    required this.adFallbackWarn,
  });

  final Color canvas;
  final Color subtleSurface;
  final Color elevatedSurface;
  final Color surfaceTint;
  final Color glassSurface;
  final Color glassBorder;
  final Color glassHighlight;
  final bool isOled;
  final bool reducedTransparency;
  final double glassIntensity;
  final Color ambientGlow;
  final Color secondaryGlow;
  final Color mutedText;
  final Color accent;
  final Color readableAccent;
  final Color controlAccent;
  final Color accentForeground;
  final Color accentSoft;
  final Color adShieldSuccess;
  final Color adFallbackWarn;

  @override
  GemiNekoSemanticColors copyWith({
    Color? canvas,
    Color? subtleSurface,
    Color? elevatedSurface,
    Color? surfaceTint,
    Color? glassSurface,
    Color? glassBorder,
    Color? glassHighlight,
    bool? isOled,
    bool? reducedTransparency,
    double? glassIntensity,
    Color? ambientGlow,
    Color? secondaryGlow,
    Color? mutedText,
    Color? accent,
    Color? readableAccent,
    Color? controlAccent,
    Color? accentForeground,
    Color? accentSoft,
    Color? adShieldSuccess,
    Color? adFallbackWarn,
  }) {
    return GemiNekoSemanticColors(
      canvas: canvas ?? this.canvas,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      surfaceTint: surfaceTint ?? this.surfaceTint,
      glassSurface: glassSurface ?? this.glassSurface,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      isOled: isOled ?? this.isOled,
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      glassIntensity: glassIntensity ?? this.glassIntensity,
      ambientGlow: ambientGlow ?? this.ambientGlow,
      secondaryGlow: secondaryGlow ?? this.secondaryGlow,
      mutedText: mutedText ?? this.mutedText,
      accent: accent ?? this.accent,
      readableAccent: readableAccent ?? this.readableAccent,
      controlAccent: controlAccent ?? this.controlAccent,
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
      surfaceTint:
          Color.lerp(surfaceTint, other.surfaceTint, t) ?? surfaceTint,
      glassSurface:
          Color.lerp(glassSurface, other.glassSurface, t) ?? glassSurface,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      glassHighlight:
          Color.lerp(glassHighlight, other.glassHighlight, t) ?? glassHighlight,
      isOled: t < 0.5 ? isOled : other.isOled,
      reducedTransparency:
          t < 0.5 ? reducedTransparency : other.reducedTransparency,
      glassIntensity:
          glassIntensity + (other.glassIntensity - glassIntensity) * t,
      ambientGlow: Color.lerp(ambientGlow, other.ambientGlow, t) ?? ambientGlow,
      secondaryGlow:
          Color.lerp(secondaryGlow, other.secondaryGlow, t) ?? secondaryGlow,
      mutedText: Color.lerp(mutedText, other.mutedText, t) ?? mutedText,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      readableAccent:
          Color.lerp(readableAccent, other.readableAccent, t) ?? readableAccent,
      controlAccent:
          Color.lerp(controlAccent, other.controlAccent, t) ?? controlAccent,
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

  static const Color animeCyan = Color(0xFF38BDF8);
  static const Color cinemaCrimson = Color(0xFFF0526E);
  static const Color mangaRose = Color(0xFFF472B6);

  static const List<GemiNekoMoodPreset> moodPresets = <GemiNekoMoodPreset>[
    GemiNekoMoodPreset(
      id: 'cyan',
      name: '海盐青',
      seedColor: Color(0xFF38BDF8),
      secondaryGlow: Color(0xFF6366F1),
      tintedDarkCanvas: Color(0xFF0B0F17),
      lightCanvas: Color(0xFFEFF4F9),
      ambientGlow: Color(0xFF143C5A),
    ),
    GemiNekoMoodPreset(
      id: 'crimson',
      name: '银幕红',
      seedColor: Color(0xFFF0526E),
      secondaryGlow: Color(0xFFA855F7),
      tintedDarkCanvas: Color(0xFF130B0F),
      lightCanvas: Color(0xFFF6F0F2),
      ambientGlow: Color(0xFF56162A),
    ),
    GemiNekoMoodPreset(
      id: 'violet',
      name: '极光紫',
      seedColor: Color(0xFFA78BFA),
      secondaryGlow: Color(0xFF38BDF8),
      tintedDarkCanvas: Color(0xFF0E0C18),
      lightCanvas: Color(0xFFF2F0F8),
      ambientGlow: Color(0xFF3A2468),
    ),
    GemiNekoMoodPreset(
      id: 'emerald',
      name: '森雾绿',
      seedColor: Color(0xFF34D399),
      secondaryGlow: Color(0xFF22D3EE),
      tintedDarkCanvas: Color(0xFF091310),
      lightCanvas: Color(0xFFEEF5F2),
      ambientGlow: Color(0xFF104939),
    ),
    GemiNekoMoodPreset(
      id: 'amber',
      name: '胶片琥',
      seedColor: Color(0xFFF2AA3A),
      secondaryGlow: Color(0xFFFB7185),
      tintedDarkCanvas: Color(0xFF140F09),
      lightCanvas: Color(0xFFF6F1EA),
      ambientGlow: Color(0xFF52330D),
    ),
    GemiNekoMoodPreset(
      id: 'sakura',
      name: '樱桃粉',
      seedColor: Color(0xFFF472B6),
      secondaryGlow: Color(0xFFA78BFA),
      tintedDarkCanvas: Color(0xFF150D12),
      lightCanvas: Color(0xFFF7EFF4),
      ambientGlow: Color(0xFF521C38),
    ),
    GemiNekoMoodPreset(
      id: 'lime',
      name: '赛博柠',
      seedColor: Color(0xFFA3E635),
      secondaryGlow: Color(0xFF2DD4BF),
      tintedDarkCanvas: Color(0xFF0D120A),
      lightCanvas: Color(0xFFF1F5EB),
      ambientGlow: Color(0xFF2E4410),
    ),
    GemiNekoMoodPreset(
      id: 'mono',
      name: '极简银',
      seedColor: Color(0xFFCBD5E1),
      secondaryGlow: Color(0xFF64748B),
      tintedDarkCanvas: Color(0xFF0C0D11),
      lightCanvas: Color(0xFFEFF1F5),
      ambientGlow: Color(0xFF2A3140),
      isMonochrome: true,
    ),
  ];

  /// 为自定义主色推导和谐伴生光色（色相偏移 +38°，克制饱和度避免刺眼荧光）。
  static Color companionGlow(Color primary) {
    final HSLColor hsl = HSLColor.fromColor(primary);
    if (hsl.saturation < 0.08) {
      return HSLColor.fromAHSL(
        1,
        215,
        0.22,
        hsl.lightness.clamp(0.45, 0.62),
      ).toColor();
    }
    final double shiftedHue = (hsl.hue + 38.0) % 360.0;
    return HSLColor.fromAHSL(
      1,
      shiftedHue,
      hsl.saturation.clamp(0.44, 0.78),
      hsl.lightness.clamp(0.48, 0.66),
    ).toColor();
  }

  /// 计算色球斜向双色渐变尾端色，同时确保选中勾选图标在渐变两端均满足 WCAG ≥ 4.5:1。
  static Color swatchSecondaryColor(GemiNekoMoodPreset preset) {
    final Color fg = contrastForeground(preset.seedColor);
    for (final double blend in const <double>[0.32, 0.24, 0.16, 0.08]) {
      final Color candidate =
          Color.lerp(preset.seedColor, preset.secondaryGlow, blend) ??
          preset.seedColor;
      if (contrastRatio(candidate, fg) >= 4.5) {
        return candidate;
      }
    }
    return preset.seedColor;
  }

  static GemiNekoMoodPreset presetById(String id) {
    for (final GemiNekoMoodPreset preset in moodPresets) {
      if (preset.id == id) return preset;
    }
    return moodPresets.first;
  }

  /// sRGB Porter-Duff `srcOver` 精确合成（用于计算半透明卡片与氛围光叠层后的真实背景色）。
  static Color alphaComposite(Color foreground, Color background) {
    final double a = foreground.a;
    if (a >= 1.0) return foreground.withValues(alpha: 1.0);
    if (a <= 0.0) return background.withValues(alpha: 1.0);
    final double inv = 1.0 - a;
    return Color.from(
      alpha: 1.0,
      red: foreground.r * a + background.r * inv,
      green: foreground.g * a + background.g * inv,
      blue: foreground.b * a + background.b * inv,
    );
  }

  /// 将用于背景光晕/光束的色彩收敛到安全亮度带：
  /// - 暗色模式限制明度上限（≤ 0.44），防止高亮自定义色（如纯白）洗白阅读区；
  /// - 浅色模式限制明度下限（≥ 0.56），防止纯黑自定义色在浅色纸面形成脏灰污斑。
  static Color ambientTintColor(Color color, {required bool isDark}) {
    final HSLColor hsl = HSLColor.fromColor(color.withValues(alpha: 1.0));
    if (isDark) {
      return hsl
          .withSaturation(hsl.saturation.clamp(0.0, 0.80))
          .withLightness(hsl.lightness.clamp(0.18, 0.44))
          .toColor();
    }
    return hsl
        .withSaturation(hsl.saturation.clamp(0.0, 0.72))
        .withLightness(hsl.lightness.clamp(0.56, 0.78))
        .toColor();
  }

  /// 计算非 OLED 画布在极光柔光与放映光束叠层下的最坏合成裸背景列表。
  static List<Color> worstAmbientCanvases({
    required Color canvas,
    required Color primary,
    required Color secondary,
    required bool isDark,
  }) {
    final Color p = ambientTintColor(primary, isDark: isDark);
    final Color s = ambientTintColor(secondary, isDark: isDark);
    final Color beamPeak = alphaComposite(
      p.withValues(alpha: isDark ? 0.15 : 0.12),
      alphaComposite(p.withValues(alpha: isDark ? 0.13 : 0.11), canvas),
    );
    final Color auroraPrimaryPeak = alphaComposite(
      p.withValues(alpha: isDark ? 0.22 : 0.15),
      alphaComposite(s.withValues(alpha: isDark ? 0.08 : 0.05), canvas),
    );
    final Color auroraSecondaryPeak = alphaComposite(
      s.withValues(alpha: isDark ? 0.20 : 0.14),
      alphaComposite(p.withValues(alpha: isDark ? 0.06 : 0.04), canvas),
    );
    return <Color>[beamPeak, auroraPrimaryPeak, auroraSecondaryPeak];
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
        ? const Color(0xFF11141B)
        : isDark
            ? Color.lerp(canvas, const Color(0xFFFFFFFF), 0.085)!
            : const Color(0xFFFFFFFF);

    final Color surfaceTint = (isOled || config.reducedTransparency)
        ? elevatedSurface
        : isDark
            ? elevatedSurface.withValues(alpha: 0.80)
            : const Color(0xFFFFFFFF).withValues(alpha: 0.90);

    final Color subtleSurface = isOled
        ? const Color(0xFF161A23)
        : isDark
            ? const Color(0xFFFFFFFF).withValues(alpha: 0.075)
            : const Color(0xFF0F172A).withValues(alpha: 0.055);

    final Color glassSurface = config.reducedTransparency
        ? elevatedSurface
        : isOled
            ? const Color(0xFF10131C).withValues(alpha: 0.72)
            : isDark
                ? Color.lerp(canvas, const Color(0xFF1E293B), 0.56)!
                    .withValues(alpha: 0.56)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.72);

    final Color glassBorder = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: isOled ? 0.16 : 0.18)
        : const Color(0xFF0F172A).withValues(alpha: 0.10);

    final Color glassHighlight = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: 0.34)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.92);

    // 三级护眼文字阶梯：暗色柔白去刺眼、浅色墨灰增书刊层次。
    final Color primaryInk =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF111827);
    final Color baseMutedInk =
        isDark ? const Color(0xFFA6B1C2) : const Color(0xFF4B5563);
    final Color secondaryGlow = config.effectiveSecondaryGlowColor(
      activeChannel: activeChannel,
    );

    // 真实合成最坏表面集合：涵盖纯画布、不透明卡片、氛围背景高光区及半透明卡片叠层。
    final List<Color> ambientPeaks = isOled
        ? const <Color>[]
        : worstAmbientCanvases(
            canvas: canvas,
            primary: seed,
            secondary: secondaryGlow,
            isDark: isDark,
          );
    final List<Color> cardSurfaces = <Color>[
      elevatedSurface,
      if (!isOled && !config.reducedTransparency)
        for (final Color bg in <Color>[canvas, ...ambientPeaks])
          alphaComposite(surfaceTint, bg),
    ];
    final List<Color> allTextSurfaces = <Color>[
      canvas,
      ...ambientPeaks,
      ...cardSurfaces,
    ];

    bool meetsContrast(Color candidate, List<Color> surfaces, double minRatio) {
      for (final Color surface in surfaces) {
        if (contrastRatio(candidate, surface) < minRatio) return false;
      }
      return true;
    }

    final Color mutedInk = _resolveContrastColor(
      preferred: baseMutedInk,
      fallback: primaryInk,
      passes: (Color c) => meetsContrast(c, allTextSurfaces, 4.5),
    );

    final Color readableAccent = _resolveReadableAccent(
      seed: seed,
      schemePrimary: baseScheme.primary,
      fallbackInk: primaryInk,
      passes: (Color c) => meetsContrast(c, allTextSurfaces, 4.5),
    );

    final Color inactiveTrackRaw = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFF0F172A).withValues(alpha: 0.12);
    final List<Color> inactiveTrackSurfaces = <Color>[
      for (final Color card in cardSurfaces)
        alphaComposite(inactiveTrackRaw, card),
    ];

    // Switch / Slider / 不透明侧栏选中指示器：对卡片 ≥ 4.5:1 且对未激活轨道 ≥ 3.0:1。
    final Color activeControlAccent = _resolveReadableAccent(
      seed: seed,
      schemePrimary: readableAccent,
      fallbackInk: primaryInk,
      passes: (Color c) =>
          meetsContrast(c, cardSurfaces, 4.5) &&
          meetsContrast(c, inactiveTrackSurfaces, 3.0),
    );
    final Color activeControlFg = contrastForeground(activeControlAccent);

    final Color adShieldSuccess = _resolveContrastColor(
      preferred: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
      fallback: primaryInk,
      passes: (Color c) => meetsContrast(c, allTextSurfaces, 4.5),
    );

    final ColorScheme scheme = baseScheme.copyWith(
      primary: seed,
      onPrimary: accentFg,
      secondary: secondaryGlow,
      surface: canvas,
      onSurface: primaryInk,
      onSurfaceVariant: mutedInk,
      surfaceContainerHighest: elevatedSurface,
    );

    final GemiNekoSemanticColors semantic = GemiNekoSemanticColors(
      canvas: canvas,
      subtleSurface: subtleSurface,
      elevatedSurface: elevatedSurface,
      surfaceTint: surfaceTint,
      glassSurface: glassSurface,
      glassBorder: glassBorder,
      glassHighlight: glassHighlight,
      isOled: isOled,
      reducedTransparency: config.reducedTransparency,
      glassIntensity: config.glassIntensity.clamp(0.0, 1.0).toDouble(),
      ambientGlow: config.effectiveAmbientColor(activeChannel: activeChannel),
      secondaryGlow: secondaryGlow,
      mutedText: mutedInk,
      accent: seed,
      readableAccent: readableAccent,
      controlAccent: activeControlAccent,
      accentForeground: accentFg,
      accentSoft: seed.withValues(alpha: isDark ? 0.20 : 0.14),
      adShieldSuccess: adShieldSuccess,
      adFallbackWarn:
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
    );

    final TextTheme baseText = (isDark ? ThemeData.dark() : ThemeData.light())
        .textTheme
        .apply(bodyColor: primaryInk, displayColor: primaryInk);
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
        color: mutedInk,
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
        color: glassBorder.withValues(alpha: isDark ? 0.62 : 0.80),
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
        foregroundColor: primaryInk,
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
          side: BorderSide(color: glassBorder.withValues(alpha: 0.78)),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: WidgetStateBorderSide.resolveWith((Set<WidgetState> states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: readableAccent, width: 1.5);
          }
          return BorderSide(
            color: glassBorder.withValues(alpha: isDark ? 0.65 : 0.85),
            width: 0.8,
          );
        }),
        backgroundColor: subtleSurface,
        selectedColor: readableAccent.withValues(alpha: isDark ? 0.24 : 0.16),
        secondarySelectedColor: readableAccent.withValues(
          alpha: isDark ? 0.24 : 0.16,
        ),
        checkmarkColor: readableAccent,
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: primaryInk,
          fontWeight: FontWeight.w800,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return mutedInk.withValues(alpha: 0.45);
          }
          if (states.contains(WidgetState.selected)) {
            return activeControlFg;
          }
          return isDark ? const Color(0xFFCBD5E1) : const Color(0xFF64748B);
        }),
        trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return subtleSurface;
          }
          if (states.contains(WidgetState.selected)) {
            return activeControlAccent;
          }
          return subtleSurface;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return glassBorder.withValues(alpha: isDark ? 0.8 : 0.95);
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: activeControlAccent,
        inactiveTrackColor: inactiveTrackRaw,
        thumbColor: activeControlAccent,
        overlayColor: activeControlAccent.withValues(alpha: 0.16),
        trackHeight: 4,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: readableAccent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: readableAccent,
          side: BorderSide(color: glassBorder.withValues(alpha: 0.92)),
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
          side: BorderSide(color: glassBorder.withValues(alpha: 0.78)),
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

  static Color _resolveReadableAccent({
    required Color seed,
    required Color schemePrimary,
    required Color fallbackInk,
    required bool Function(Color) passes,
  }) {
    if (passes(seed)) return seed;
    if (passes(schemePrimary)) return schemePrimary;
    return _resolveContrastColor(
      preferred: seed,
      fallback: fallbackInk,
      passes: passes,
    );
  }

  static Color _resolveContrastColor({
    required Color preferred,
    required Color fallback,
    required bool Function(Color) passes,
  }) {
    if (passes(preferred)) return preferred;
    double lo = 0.0;
    double hi = 1.0;
    for (int i = 0; i < 12; i++) {
      final double mid = (lo + hi) * 0.5;
      final Color candidate =
          Color.lerp(preferred, fallback, mid) ?? fallback;
      if (passes(candidate)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return Color.lerp(preferred, fallback, hi) ?? fallback;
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
