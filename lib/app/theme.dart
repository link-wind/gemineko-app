import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// 应用内容频道枚举（保留三频道识别色，支持按需与全局强调色联动）。
enum GemiNekoChannel {
  cinema('影视', Color(0xFFF43F5E), Color(0xFFA855F7)),
  anime('番剧', Color(0xFF38BDF8), Color(0xFF6366F1)),
  manga('漫画', Color(0xFFF59E0B), Color(0xFFFB7185));

  const GemiNekoChannel(this.label, this.accentColor, this.secondaryGlow);

  final String label;
  final Color accentColor;
  final Color secondaryGlow;
}

/// 四档外观模式：跟随系统、曜石深色（默认）、OLED 纯黑、晨雾浅色。
///
/// 保持既有枚举标识（`tintedDark` / `oledBlack` / `magazineLight`）并新增 `system`，
/// 100% 兼容已有 Drift 与 v1 备份。
enum GemiNekoSurfaceMode {
  system('跟随系统'),
  tintedDark('曜石深色'),
  oledBlack('OLED 纯黑'),
  magazineLight('晨雾浅色');

  const GemiNekoSurfaceMode(this.label);

  final String label;

  /// 将「跟随系统」按当前系统亮度解析为具体外观模式。
  GemiNekoSurfaceMode resolve(Brightness platformBrightness) {
    if (this != GemiNekoSurfaceMode.system) return this;
    return platformBrightness == Brightness.dark
        ? GemiNekoSurfaceMode.tintedDark
        : GemiNekoSurfaceMode.magazineLight;
  }

  bool isDarkFor(Brightness platformBrightness) =>
      resolve(platformBrightness) != GemiNekoSurfaceMode.magazineLight;

  bool get isDark => this != GemiNekoSurfaceMode.magazineLight;
}

/// 三档校准玻璃材质（仅悬浮操控层启用折射，结构侧栏轻磨砂，内容层严禁模糊污染）。
enum GemiNekoGlassStyle {
  liquid('液态通透'),
  frosted('轻柔磨砂'),
  solid('实色高对比');

  const GemiNekoGlassStyle(this.label);

  final String label;
}

/// 历史 v1 备份兼容枚举（新架构已统一为纯净画布 + 封面动态氛围光，仅保留字段反序列化兼容）。
enum GemiNekoBackgroundStyle {
  aurora('微光'),
  beam('影院'),
  minimal('纯净');

  const GemiNekoBackgroundStyle(this.label);

  final String label;
}

/// 情绪主题色预设（与中性画布解耦，仅作用于 5% 手术刀式强调位与可选极克制顶部微光）。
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
    this.presetId = 'mono',
    this.customColorValue,
    this.surfaceMode = GemiNekoSurfaceMode.tintedDark,
    this.backgroundStyle = GemiNekoBackgroundStyle.minimal,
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

  /// 将底层 `(reducedTransparency, glassIntensity)` 映射为三档校准玻璃材质，
  /// 兼顾旧版 v1 备份向下兼容与简洁直观的用户选项。
  GemiNekoGlassStyle get glassStyle {
    if (reducedTransparency || glassIntensity <= 0.02) {
      return GemiNekoGlassStyle.solid;
    }
    if (glassIntensity < 0.55) {
      return GemiNekoGlassStyle.frosted;
    }
    return GemiNekoGlassStyle.liquid;
  }

  Color effectiveSeedColor({
    GemiNekoChannel? activeChannel,
    Brightness platformBrightness = Brightness.dark,
  }) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.accentColor;
    }
    if (isCustomColor) {
      return Color(customColorValue! | 0xFF000000);
    }
    if (preset.isMonochrome) {
      return surfaceMode.isDarkFor(platformBrightness)
          ? const Color(0xFFF4F4F6)
          : const Color(0xFF18181B);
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

  /// 极简中性画布基底：彻底去除底布色偏，让影视/番剧/漫画海报成为画面的唯一主角。
  Color effectiveCanvasColor({
    GemiNekoChannel? activeChannel,
    Brightness platformBrightness = Brightness.dark,
  }) {
    final GemiNekoSurfaceMode resolved = surfaceMode.resolve(platformBrightness);
    if (resolved == GemiNekoSurfaceMode.oledBlack) {
      return const Color(0xFF000000);
    }
    if (resolved == GemiNekoSurfaceMode.magazineLight) {
      return GemiNekoTheme.lightCanvas;
    }
    return GemiNekoTheme.darkCanvas;
  }

  Color effectiveAmbientColor({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.accentColor.withValues(alpha: 0.30);
    }
    if (isCustomColor) {
      return Color(customColorValue! | 0xFF000000).withValues(alpha: 0.30);
    }
    return preset.ambientGlow;
  }

  Color effectiveSecondaryGlowColor({GemiNekoChannel? activeChannel}) {
    if (followChannelAccent && activeChannel != null) {
      return activeChannel.secondaryGlow;
    }
    if (isCustomColor) {
      return GemiNekoTheme.companionGlow(Color(customColorValue! | 0xFF000000));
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

  GemiNekoThemeConfig withGlassStyle(GemiNekoGlassStyle style) {
    // 档位未变化时保持原对象不变，避免无意覆盖旧版备份中的任意自定义 glassIntensity。
    if (style == glassStyle) return this;
    return switch (style) {
      GemiNekoGlassStyle.liquid => copyWith(
        reducedTransparency: false,
        glassIntensity: 0.85,
      ),
      GemiNekoGlassStyle.frosted => copyWith(
        reducedTransparency: false,
        glassIntensity: 0.35,
      ),
      GemiNekoGlassStyle.solid => copyWith(
        reducedTransparency: true,
        glassIntensity: 0.0,
      ),
    };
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
      elevatedSurface:
          Color.lerp(elevatedSurface, other.elevatedSurface, t) ??
          elevatedSurface,
      surfaceTint: Color.lerp(surfaceTint, other.surfaceTint, t) ?? surfaceTint,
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
      adShieldSuccess:
          Color.lerp(adShieldSuccess, other.adShieldSuccess, t) ??
          adShieldSuccess,
      adFallbackWarn:
          Color.lerp(adFallbackWarn, other.adFallbackWarn, t) ?? adFallbackWarn,
    );
  }
}

/// GemiNeko 2.0 视觉底座（Forui/shadcn 中性灰阶骨相 × NipaPlay 影院气韵 × Apple Liquid Glass 分层）。
class GemiNekoTheme {
  GemiNekoTheme._();

  static const Color darkCanvas = Color(0xFF09090B);
  static const Color lightCanvas = Color(0xFFF5F5F7);

  static const Color animeCyan = Color(0xFF38BDF8);
  static const Color cinemaCrimson = Color(0xFFF0526E);
  static const Color mangaRose = Color(0xFFF472B6);

  static const List<String> _systemFontFallback = <String>[
    '.SF Pro Text',
    'SF Pro Text',
    'PingFang SC',
    'Hiragino Sans GB',
    'Noto Sans CJK SC',
    'Helvetica Neue',
  ];

  static const List<GemiNekoMoodPreset> moodPresets = <GemiNekoMoodPreset>[
    GemiNekoMoodPreset(
      id: 'mono',
      name: '极简黑白',
      seedColor: Color(0xFFF4F4F6),
      secondaryGlow: Color(0xFF71717A),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF27272A),
      isMonochrome: true,
    ),
    GemiNekoMoodPreset(
      id: 'cyan',
      name: '冰川蓝',
      seedColor: Color(0xFF38BDF8),
      secondaryGlow: Color(0xFF6366F1),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF164E63),
    ),
    GemiNekoMoodPreset(
      id: 'crimson',
      name: '银幕红',
      seedColor: Color(0xFFF43F5E),
      secondaryGlow: Color(0xFFA855F7),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF56162A),
    ),
    GemiNekoMoodPreset(
      id: 'violet',
      name: '鸢尾紫',
      seedColor: Color(0xFF8B5CF6),
      secondaryGlow: Color(0xFF38BDF8),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF3B226B),
    ),
    GemiNekoMoodPreset(
      id: 'emerald',
      name: '松柏绿',
      seedColor: Color(0xFF10B981),
      secondaryGlow: Color(0xFF22D3EE),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF104939),
    ),
    GemiNekoMoodPreset(
      id: 'amber',
      name: '胶片琥',
      seedColor: Color(0xFFF59E0B),
      secondaryGlow: Color(0xFFFB7185),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF52330D),
    ),
    GemiNekoMoodPreset(
      id: 'sakura',
      name: '樱绯粉',
      seedColor: Color(0xFFEC4899),
      secondaryGlow: Color(0xFFA78BFA),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF521C38),
    ),
    GemiNekoMoodPreset(
      id: 'lime',
      name: '青柠',
      seedColor: Color(0xFF84CC16),
      secondaryGlow: Color(0xFF2DD4BF),
      tintedDarkCanvas: darkCanvas,
      lightCanvas: lightCanvas,
      ambientGlow: Color(0xFF2E4410),
    ),
  ];

  static GemiNekoMoodPreset presetById(String id) {
    for (final GemiNekoMoodPreset preset in moodPresets) {
      if (preset.id == id) return preset;
    }
    return moodPresets.first;
  }

  /// 为自定义主色推导和谐伴生光色（色相偏移 +38°，克制饱和度避免刺眼荧光）。
  static Color companionGlow(Color primary) {
    final HSLColor hsl = HSLColor.fromColor(primary);
    if (hsl.saturation < 0.08) {
      return HSLColor.fromAHSL(
        1,
        215,
        0.16,
        hsl.lightness.clamp(0.42, 0.58),
      ).toColor();
    }
    final double shiftedHue = (hsl.hue + 38.0) % 360.0;
    return HSLColor.fromAHSL(
      1,
      shiftedHue,
      hsl.saturation.clamp(0.40, 0.72),
      hsl.lightness.clamp(0.46, 0.62),
    ).toColor();
  }

  /// sRGB Porter-Duff `srcOver` 精确合成（用于计算半透明叠层后的真实背景色）。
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

  /// 计算两个颜色之间的 WCAG 2.1 对比度（1.0 ~ 21.0）。
  static double contrastRatio(Color a, Color b) {
    final double la = a.computeLuminance();
    final double lb = b.computeLuminance();
    final double lighter = la >= lb ? la : lb;
    final double darker = la >= lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// 计算高对比前景色：优先从深曜石墨与纯白中择优，临界中灰自动用纯黑兜底，保证 ≥ 4.5:1。
  static Color contrastForeground(Color background) {
    const Color darkInk = Color(0xFF09090B);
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

  /// 磨砂/液态玻璃选区透镜在极端背底（暗色下滚入纯白、浅色下滚入纯黑）时的保守最坏合成底色。
  static const Color worstDarkGlassLensBg = Color(0xFF545458);
  static const Color worstLightGlassLensBg = Color(0xFFCCCDD1);

  /// 计算液态/磨砂玻璃透明选区透镜上的高亮主题前景色（在极端背底合成下仍满足 WCAG ≥ 4.5:1）。
  static Color glassActiveAccent(Color accent, {required bool isDark}) {
    final Color worstLensBg =
        isDark ? worstDarkGlassLensBg : worstLightGlassLensBg;
    if (contrastRatio(accent, worstLensBg) >= 4.5) {
      return accent;
    }
    final Color target = isDark ? Colors.white : const Color(0xFF09090B);
    double lo = 0.0;
    double hi = 1.0;
    for (int i = 0; i < 14; i++) {
      final double mid = (lo + hi) * 0.5;
      final Color candidate = Color.lerp(accent, target, mid) ?? target;
      if (contrastRatio(candidate, worstLensBg) >= 4.55) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return Color.lerp(accent, target, hi) ?? target;
  }

  /// 计算液态玻璃选中胶囊顶端高光色，同时保证前景色对比度 ≥ 4.5:1。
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

  /// 构建与 [GemiNekoThemeConfig] 1:1 联动的 Forui 主题（含 Touch / Desktop 自适应密度与 Lucide 图标）。
  static FThemeData buildForui(
    GemiNekoThemeConfig config, {
    GemiNekoChannel? activeChannel,
    required bool touch,
    Brightness platformBrightness = Brightness.dark,
  }) {
    final GemiNekoSurfaceMode resolvedMode = config.surfaceMode.resolve(
      platformBrightness,
    );
    final ThemeData material = build(
      config,
      activeChannel: activeChannel,
      platformBrightness: platformBrightness,
    );
    final GemiNekoSemanticColors gemi =
        material.extension<GemiNekoSemanticColors>()!;
    final bool isDark = resolvedMode.isDark;

    final FColors colors = FColors(
      brightness: isDark ? Brightness.dark : Brightness.light,
      systemOverlayStyle: isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      barrier: isDark ? const Color(0x88000000) : const Color(0x3809090B),
      background: gemi.canvas,
      foreground: material.colorScheme.onSurface,
      primary: gemi.controlAccent,
      primaryForeground: contrastForeground(gemi.controlAccent),
      secondary: gemi.subtleSurface,
      secondaryForeground: material.colorScheme.onSurface,
      muted: gemi.subtleSurface,
      mutedForeground: gemi.mutedText,
      destructive: material.colorScheme.error,
      destructiveForeground: material.colorScheme.onError,
      error: material.colorScheme.error,
      errorForeground: material.colorScheme.onError,
      card: gemi.elevatedSurface,
      border: gemi.glassBorder,
    );

    final FThemeData baseForui = FThemeData(
      debugLabel:
          'GemiNeko ${resolvedMode.name} ${touch ? 'Touch' : 'Desktop'}',
      colors: colors,
      touch: touch,
      icons: const FIcons.lucide(),
      hapticFeedback: const FHapticFeedback.none(),
    );
    return baseForui.copyWith(
      switchStyle: buildSwitchStyle(
        gemi,
        isDark: isDark,
        base: baseForui.switchStyle,
      ),
    );
  }

  /// 生成满足全矩阵 WCAG 对比度（含开启/关闭/禁用四态及暗色实底抽屉）的 Forui [FSwitchStyle]。
  static FSwitchStyle buildSwitchStyle(
    GemiNekoSemanticColors gemi, {
    required bool isDark,
    FSwitchStyle? base,
  }) {
    final Color onTrack = gemi.controlAccent;
    final Color onThumb = contrastForeground(onTrack);
    final Color offTrack = isDark
        ? const Color(0xFF6D6D7A)
        : const Color(0xFF8A8A94);
    final Color offThumb = isDark
        ? const Color(0xFFF4F4F6)
        : const Color(0xFFFFFFFF);
    final Color disabledOffTrack = isDark
        ? const Color(0xFF696976)
        : const Color(0xFF8C8C96);
    final Color disabledOffThumb = isDark
        ? const Color(0xFFDFDFE6)
        : const Color(0xFFFFFFFF);
    final List<Color> switchSurfaces = <Color>[
      gemi.elevatedSurface,
      if (isDark) const Color(0xFF1A1C24),
    ];
    final Color rawDisabledOn =
        Color.lerp(
          onTrack,
          isDark ? const Color(0xFF9E9EAA) : const Color(0xFF52525B),
          0.32,
        ) ??
        onTrack;
    final Color disabledOnTrack = _resolveContrastColor(
      preferred: rawDisabledOn,
      fallback: onTrack,
      passes: (Color c) => switchSurfaces.every(
        (Color s) => contrastRatio(c, s) >= 3.0,
      ),
    );
    final Color disabledOnThumb = contrastForeground(disabledOnTrack);
    final FSwitchStyle fallbackSwitch =
        base ??
        (isDark
            ? FTheme.neutral.dark.touch.switchStyle
            : FTheme.neutral.light.touch.switchStyle);
    return FSwitchStyle(
      focusColor: onTrack,
      trackColor: FVariants<FSwitchVariantConstraint, FSwitchVariant, Color, Delta>(
        offTrack,
        variants: <List<FSwitchVariantConstraint>, Color>{
          <FSwitchVariantConstraint>[FSwitchVariant.disabled]: disabledOffTrack,
          <FSwitchVariantConstraint>[FSwitchVariant.selected]: onTrack,
          <FSwitchVariantConstraint>[
            FSwitchVariant.selected.and(FSwitchVariant.disabled),
          ]: disabledOnTrack,
        },
      ),
      thumbColor: FVariants<FSwitchVariantConstraint, FSwitchVariant, Color, Delta>(
        offThumb,
        variants: <List<FSwitchVariantConstraint>, Color>{
          <FSwitchVariantConstraint>[FSwitchVariant.disabled]: disabledOffThumb,
          <FSwitchVariantConstraint>[FSwitchVariant.selected]: onThumb,
          <FSwitchVariantConstraint>[
            FSwitchVariant.selected.and(FSwitchVariant.disabled),
          ]: disabledOnThumb,
        },
      ),
      leadingLabelStyle: fallbackSwitch.leadingLabelStyle,
      trailingLabelStyle: fallbackSwitch.trailingLabelStyle,
    );
  }

  static ThemeData build(
    GemiNekoThemeConfig config, {
    GemiNekoChannel? activeChannel,
    Brightness platformBrightness = Brightness.dark,
  }) {
    final GemiNekoSurfaceMode resolvedMode = config.surfaceMode.resolve(
      platformBrightness,
    );
    final bool isDark = resolvedMode.isDark;
    final bool isOled = resolvedMode == GemiNekoSurfaceMode.oledBlack;
    final Color seed = config.effectiveSeedColor(
      activeChannel: activeChannel,
      platformBrightness: platformBrightness,
    );
    final Color canvas = config.effectiveCanvasColor(
      activeChannel: activeChannel,
      platformBrightness: platformBrightness,
    );
    final Color accentFg = contrastForeground(seed);

    final bool useNeutralScheme =
        !config.followChannelAccent &&
        !config.isCustomColor &&
        config.preset.isMonochrome;

    final ColorScheme baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: isDark ? Brightness.dark : Brightness.light,
      dynamicSchemeVariant: useNeutralScheme
          ? DynamicSchemeVariant.neutral
          : DynamicSchemeVariant.tonalSpot,
    );

    // 4 层 Forui / Obsidian 极简中性表面阶梯（内容卡片保持锐利实色，绝不滥用模糊）。
    final Color elevatedSurface = isOled
        ? const Color(0xFF0D0D10)
        : isDark
        ? const Color(0xFF121216)
        : const Color(0xFFFFFFFF);

    final Color surfaceTint = elevatedSurface;

    final Color subtleSurface = isOled
        ? const Color(0xFF16161B)
        : isDark
        ? const Color(0xFF1C1C22)
        : const Color(0xFFEAECEF);

    final Color glassSurface = config.reducedTransparency || isOled
        ? elevatedSurface
        : isDark
        ? const Color(0xCC121318)
        : const Color(0xCCFFFFFF);

    // 发丝级微边框：暗色 white @ 8–10%、浅色 ink @ 7%，隐约立起层次而不抢视觉。
    final Color glassBorder = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: isOled ? 0.10 : 0.08)
        : const Color(0xFF09090B).withValues(alpha: 0.07);

    final Color glassHighlight = isDark
        ? const Color(0xFFFFFFFF).withValues(alpha: 0.28)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.94);

    // 四级护眼文字阶梯：暗色柔白去刺眼、浅色深墨增清晰度。
    final Color primaryInk =
        isDark ? const Color(0xFFF4F4F6) : const Color(0xFF111318);
    final Color baseMutedInk =
        isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
    final Color secondaryGlow = config.effectiveSecondaryGlowColor(
      activeChannel: activeChannel,
    );

    // 纯净中性画布校验集合：覆盖画布、实色卡片与次级控件表面，保证全部文字与强调色 WCAG ≥ 4.5:1。
    final List<Color> cardSurfaces = <Color>[elevatedSurface];
    final List<Color> allTextSurfaces = <Color>[
      canvas,
      elevatedSurface,
      subtleSurface,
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
        : const Color(0xFF09090B).withValues(alpha: 0.12);
    final List<Color> inactiveTrackSurfaces = <Color>[
      for (final Color card in cardSurfaces)
        alphaComposite(inactiveTrackRaw, card),
    ];

    final Color activeControlAccent = _resolveReadableAccent(
      seed: seed,
      schemePrimary: readableAccent,
      fallbackInk: primaryInk,
      passes: (Color c) =>
          meetsContrast(c, allTextSurfaces, 4.5) &&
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
      accentSoft: seed.withValues(alpha: isDark ? 0.16 : 0.12),
      adShieldSuccess: adShieldSuccess,
      adFallbackWarn:
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
    );

    // 克制的原生系统字阶：苹方 Medium(w500) 为 UI 主力、Semibold(w600) 分区、Bold(w700) 仅给主标题。
    final TextTheme baseText = (isDark ? ThemeData.dark() : ThemeData.light())
        .textTheme
        .apply(bodyColor: primaryInk, displayColor: primaryInk);
    TextStyle? tune(
      TextStyle? style, {
      required double size,
      required double height,
      required FontWeight weight,
      double? letterSpacing,
      Color? color,
      bool tabular = false,
    }) {
      return (style ?? const TextStyle()).copyWith(
        fontSize: size,
        height: height,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        color: color ?? primaryInk,
        fontFamilyFallback: _systemFontFallback,
        fontFeatures: tabular
            ? const <FontFeature>[FontFeature.tabularFigures()]
            : null,
      );
    }

    final TextTheme textTheme = baseText.copyWith(
      headlineMedium: tune(
        baseText.headlineMedium,
        size: 26,
        height: 1.22,
        weight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineSmall: tune(
        baseText.headlineSmall,
        size: 21,
        height: 1.26,
        weight: FontWeight.w600,
        letterSpacing: -0.35,
      ),
      titleLarge: tune(
        baseText.titleLarge,
        size: 18,
        height: 1.30,
        weight: FontWeight.w600,
        letterSpacing: -0.25,
      ),
      titleMedium: tune(
        baseText.titleMedium,
        size: 15,
        height: 1.36,
        weight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      titleSmall: tune(
        baseText.titleSmall,
        size: 13.5,
        height: 1.35,
        weight: FontWeight.w500,
      ),
      bodyLarge: tune(
        baseText.bodyLarge,
        size: 15,
        height: 1.52,
        weight: FontWeight.w400,
      ),
      bodyMedium: tune(
        baseText.bodyMedium,
        size: 14,
        height: 1.50,
        weight: FontWeight.w400,
      ),
      bodySmall: tune(
        baseText.bodySmall,
        size: 12,
        height: 1.42,
        weight: FontWeight.w400,
        color: mutedInk,
        tabular: true,
      ),
      labelLarge: tune(
        baseText.labelLarge,
        size: 13.5,
        height: 1.25,
        weight: FontWeight.w500,
      ),
      labelMedium: tune(
        baseText.labelMedium,
        size: 12,
        height: 1.25,
        weight: FontWeight.w500,
      ),
    );

    final OutlineInputBorder restingInputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: glassBorder, width: 0.75),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: canvas,
      splashFactory:
          isOled ? NoSplash.splashFactory : InkSparkle.splashFactory,
      highlightColor: isOled ? Colors.transparent : null,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: primaryInk,
      ),
      dividerTheme: DividerThemeData(
        color: glassBorder,
        thickness: 0.5,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 14,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: glassBorder, width: 0.75),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: WidgetStateBorderSide.resolveWith((Set<WidgetState> states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: readableAccent, width: 1.25);
          }
          return BorderSide(color: glassBorder, width: 0.6);
        }),
        backgroundColor: subtleSurface,
        selectedColor: readableAccent.withValues(alpha: isDark ? 0.18 : 0.12),
        secondarySelectedColor: readableAccent.withValues(
          alpha: isDark ? 0.18 : 0.12,
        ),
        checkmarkColor: readableAccent,
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: primaryInk,
          fontWeight: FontWeight.w600,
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
          return isDark ? const Color(0xFFD4D4D8) : const Color(0xFF71717A);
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
          return glassBorder;
        }),
        trackOutlineWidth: const WidgetStatePropertyAll<double>(0.75),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: activeControlAccent,
        inactiveTrackColor: inactiveTrackRaw,
        thumbColor: activeControlAccent,
        overlayColor: activeControlAccent.withValues(alpha: 0.14),
        trackHeight: 3.5,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: readableAccent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: readableAccent,
          side: BorderSide(color: glassBorder, width: 0.8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: readableAccent,
        selectionHandleColor: readableAccent,
        selectionColor: readableAccent.withValues(alpha: 0.22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtleSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: restingInputBorder,
        enabledBorder: restingInputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: readableAccent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.error, width: 1.1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.error, width: 1.4),
        ),
        floatingLabelStyle: TextStyle(color: readableAccent),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: elevatedSurface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: glassBorder, width: 0.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: seed,
          foregroundColor: accentFg,
          side: !isDark && contrastRatio(seed, canvas) < 2.2
              ? BorderSide(color: glassBorder, width: 0.9)
              : BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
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
