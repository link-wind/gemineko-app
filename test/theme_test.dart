import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('八种主题色预设分别注入 Material 和语义色（默认极简黑白）', () {
    expect(const GemiNekoThemeConfig().presetId, 'mono');
    const Map<String, int> seeds = {
      'mono': 0xfff4f4f6,
      'cyan': 0xff38bdf8,
      'crimson': 0xfff43f5e,
      'violet': 0xff8b5cf6,
      'emerald': 0xff10b981,
      'amber': 0xfff59e0b,
      'sakura': 0xffec4899,
      'lime': 0xff84cc16,
    };
    expect(
      GemiNekoTheme.moodPresets.map((p) => p.id),
      orderedEquals(seeds.keys),
    );
    for (final MapEntry<String, int> entry in seeds.entries) {
      final GemiNekoThemeConfig config = GemiNekoThemeConfig(
        presetId: entry.key,
      );
      final ThemeData theme = GemiNekoTheme.build(config);
      final GemiNekoSemanticColors semantic = theme
          .extension<GemiNekoSemanticColors>()!;
      expect(theme.colorScheme.primary.toARGB32(), entry.value);
      expect(semantic.accent, Color(entry.value));
      expect(semantic.secondaryGlow, config.preset.secondaryGlow);
      expect(theme.scaffoldBackgroundColor, config.preset.tintedDarkCanvas);
      expect(
        GemiNekoTheme.contrastRatio(
          GemiNekoTheme.contrastForeground(config.preset.seedColor),
          config.preset.seedColor,
        ),
        greaterThanOrEqualTo(4.5),
        reason: '预设 ${entry.key} 单色色点勾选对比度不足',
      );
    }
  });
  test('跟随系统、曜石深色、OLED 纯黑、晨雾浅色分别解析正确画布与亮度', () {
    expect(GemiNekoSurfaceMode.values, hasLength(4));
    expect(GemiNekoBackgroundStyle.values, hasLength(3));
    const Map<GemiNekoSurfaceMode, int> expectedDark = {
      GemiNekoSurfaceMode.system: 0xff09090b,
      GemiNekoSurfaceMode.tintedDark: 0xff09090b,
      GemiNekoSurfaceMode.oledBlack: 0xff000000,
      GemiNekoSurfaceMode.magazineLight: 0xfff5f5f7,
    };
    for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values) {
      final ThemeData theme = GemiNekoTheme.build(
        GemiNekoThemeConfig(surfaceMode: mode),
        platformBrightness: Brightness.dark,
      );
      expect(theme.scaffoldBackgroundColor.toARGB32(), expectedDark[mode]);
      expect(
        theme.brightness,
        mode.isDarkFor(Brightness.dark) ? Brightness.dark : Brightness.light,
      );
    }
    // 跟随系统在浅色平台下自动解析为晨雾浅色 + 极简黑白墨黑主色 #18181B
    final ThemeData systemLight = GemiNekoTheme.build(
      const GemiNekoThemeConfig(surfaceMode: GemiNekoSurfaceMode.system),
      platformBrightness: Brightness.light,
    );
    expect(systemLight.brightness, Brightness.light);
    expect(systemLight.scaffoldBackgroundColor, const Color(0xFFF5F5F7));
    expect(systemLight.colorScheme.primary, const Color(0xFF18181B));
  });
  test('频道随动优先于自定义，关闭后恢复自定义颜色与衍生伴生光', () {
    const GemiNekoThemeConfig custom = GemiNekoThemeConfig(
      presetId: 'custom',
      customColorValue: 0xff123456,
    );
    expect(
      GemiNekoChannel.values.map((channel) => channel.accentColor),
      const [Color(0xfff43f5e), Color(0xff38bdf8), Color(0xfff59e0b)],
    );
    for (final GemiNekoChannel channel in GemiNekoChannel.values) {
      final ThemeData following = GemiNekoTheme.build(
        custom.copyWith(followChannelAccent: true),
        activeChannel: channel,
      );
      expect(following.colorScheme.primary, channel.accentColor);
      expect(
        following.extension<GemiNekoSemanticColors>()!.secondaryGlow,
        channel.secondaryGlow,
      );
      final ThemeData customTheme = GemiNekoTheme.build(
        custom,
        activeChannel: channel,
      );
      expect(customTheme.colorScheme.primary, const Color(0xff123456));
      expect(
        customTheme.extension<GemiNekoSemanticColors>()!.secondaryGlow,
        GemiNekoTheme.companionGlow(const Color(0xff123456)),
      );
    }
  });
  test('全部情绪色预设与边界自定义色的前景色均满足 WCAG 4.5:1', () {
    for (final GemiNekoMoodPreset preset in GemiNekoTheme.moodPresets) {
      final Color fg = GemiNekoTheme.contrastForeground(preset.seedColor);
      expect(
        GemiNekoTheme.contrastRatio(preset.seedColor, fg),
        greaterThanOrEqualTo(4.5),
        reason: '预设 ${preset.id} 对比度不足',
      );
    }

    const List<Color> edgeColors = <Color>[
      Color(0xFF000000),
      Color(0xFFFFFFFF),
      Color(0xFF777777),
      Color(0xFF120333),
      Color(0xFFB4F02E),
      Color(0xFF00B4F0),
      Color(0xFFF43F5E),
    ];
    for (final Color color in edgeColors) {
      final Color fg = GemiNekoTheme.contrastForeground(color);
      expect(
        GemiNekoTheme.contrastRatio(color, fg),
        greaterThanOrEqualTo(4.5),
        reason: '自定义色 ${color.toARGB32().toRadixString(16)} 对比度不足',
      );
    }

    // 临界中灰 #767676 叠加液态玻璃选中胶囊顶端高光后，最差对比度仍需 ≥ 4.5:1
    for (final Color pillAccent in <Color>[
      const Color(0xFF767676),
      for (final GemiNekoMoodPreset p in GemiNekoTheme.moodPresets) p.seedColor,
    ]) {
      final Color fg = GemiNekoTheme.contrastForeground(pillAccent);
      final Color top = GemiNekoTheme.liquidPillTopColor(pillAccent, fg);
      expect(
        GemiNekoTheme.contrastRatio(top, fg),
        greaterThanOrEqualTo(4.5),
        reason: '液态胶囊顶端高光色对比度不足: ${pillAccent.toARGB32().toRadixString(16)}',
      );
    }

    // 液态玻璃水晶选区透镜上的高亮主题前景色在明暗两态均满足 WCAG ≥ 4.5:1
    const Color darkLensWorst = Color(0xFF383842);
    const Color lightLensWorst = Color(0xFFE0E3EB);
    for (final Color accent in <Color>[
      const Color(0xFF000000),
      const Color(0xFFFFFFFF),
      const Color(0xFF767676),
      const Color(0xFF120333),
      for (final GemiNekoMoodPreset p in GemiNekoTheme.moodPresets) p.seedColor,
    ]) {
      final Color onDarkGlass = GemiNekoTheme.glassActiveAccent(
        accent,
        isDark: true,
      );
      final Color onLightGlass = GemiNekoTheme.glassActiveAccent(
        accent,
        isDark: false,
      );
      expect(
        GemiNekoTheme.contrastRatio(onDarkGlass, darkLensWorst),
        greaterThanOrEqualTo(4.5),
        reason: '暗色玻璃透镜高亮色对比度不足: ${accent.toARGB32().toRadixString(16)}',
      );
      expect(
        GemiNekoTheme.contrastRatio(onLightGlass, lightLensWorst),
        greaterThanOrEqualTo(4.5),
        reason: '浅色玻璃透镜高亮色对比度不足: ${accent.toARGB32().toRadixString(16)}',
      );
    }

    // 杂志浅色与暗黑三基底下，TextButton 与 OutlinedButton 的前景色对画布及卡片表面均满足 4.5:1
    for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values) {
      for (final GemiNekoChannel channel in GemiNekoChannel.values) {
        final ThemeData theme = GemiNekoTheme.build(
          GemiNekoThemeConfig(surfaceMode: mode, followChannelAccent: true),
          activeChannel: channel,
        );
        final GemiNekoSemanticColors semantic = theme
            .extension<GemiNekoSemanticColors>()!;
        expect(
          semantic.accent.a,
          1.0,
          reason: '${mode.name}/${channel.name} accent 必须强制不透明',
        );
        expect(
          semantic.readableAccent.a,
          1.0,
          reason: '${mode.name}/${channel.name} readableAccent 必须强制不透明',
        );
        expect(
          semantic.controlAccent.a,
          1.0,
          reason: '${mode.name}/${channel.name} controlAccent 必须强制不透明',
        );
        final Color textFg = theme.textButtonTheme.style!.foregroundColor!
            .resolve(const <WidgetState>{})!;
        final Color outlinedFg = theme
            .outlinedButtonTheme
            .style!
            .foregroundColor!
            .resolve(const <WidgetState>{})!;
        for (final Color fg in <Color>[textFg, outlinedFg]) {
          expect(
            GemiNekoTheme.contrastRatio(fg, semantic.canvas),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${channel.name} 按钮与画布对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(fg, semantic.elevatedSurface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${channel.name} 按钮与卡片对比度不足',
          );
        }
      }
    }

    // 全矩阵真实合成对比度验证：8 套预设 + 临界自定义色 × 3 画布基底（含极光/光束最亮区与半透明卡片叠层）
    final List<(String, GemiNekoThemeConfig)> matrix =
        <(String, GemiNekoThemeConfig)>[
          for (final GemiNekoMoodPreset preset in GemiNekoTheme.moodPresets)
            (preset.id, GemiNekoThemeConfig(presetId: preset.id)),
          for (final Color c in const <Color>[
            Color(0xFF000000),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
            Color(0x00000000),
            Color(0x40123456),
            Color(0xFF767676),
            Color(0xFF818181),
            Color(0xFF8E8E8E),
            Color(0xFF8F8F8F),
            Color(0xFF909090),
            Color(0xFFFFFF00),
            Color(0xFF120333),
          ])
            (
              'custom-${c.toARGB32().toRadixString(16)}',
              GemiNekoThemeConfig(
                presetId: 'custom',
                customColorValue: c.toARGB32(),
              ),
            ),
        ];

    final List<(GemiNekoSurfaceMode, Brightness)> modeMatrix =
        <(GemiNekoSurfaceMode, Brightness)>[
          (GemiNekoSurfaceMode.system, Brightness.dark),
          (GemiNekoSurfaceMode.system, Brightness.light),
          (GemiNekoSurfaceMode.tintedDark, Brightness.dark),
          (GemiNekoSurfaceMode.oledBlack, Brightness.dark),
          (GemiNekoSurfaceMode.magazineLight, Brightness.light),
        ];

    for (final (GemiNekoSurfaceMode mode, Brightness platform) in modeMatrix) {
      final bool resolvedDark = mode.isDarkFor(platform);
      final Color actualDarkLens = GemiNekoTheme.alphaComposite(
        const Color(0x1EFFFFFF),
        GemiNekoTheme.alphaComposite(
          Colors.white.withValues(alpha: 0.055),
          GemiNekoTheme.alphaComposite(const Color(0xDE101014), Colors.white),
        ),
      );
      final Color actualLightLens = GemiNekoTheme.alphaComposite(
        const Color(0x14000000),
        GemiNekoTheme.alphaComposite(const Color(0xE8F8F9FB), Colors.black),
      );

      for (final (String label, GemiNekoThemeConfig base) in matrix) {
        final ThemeData theme = GemiNekoTheme.build(
          base.copyWith(surfaceMode: mode),
          platformBrightness: platform,
        );
        final GemiNekoSemanticColors semantic = theme
            .extension<GemiNekoSemanticColors>()!;
        expect(semantic.accent.a, 1.0, reason: '$label accent 必须强制不透明');
        expect(
          semantic.readableAccent.a,
          1.0,
          reason: '$label readableAccent 必须强制不透明',
        );
        expect(
          semantic.controlAccent.a,
          1.0,
          reason: '$label controlAccent 必须强制不透明',
        );
        final List<Color> cardSurfaces = <Color>[semantic.elevatedSurface];
        final List<Color> allSurfaces = <Color>[
          semantic.canvas,
          semantic.elevatedSurface,
          semantic.subtleSurface,
        ];

        if (mode == GemiNekoSurfaceMode.oledBlack) {
          expect(theme.splashFactory, NoSplash.splashFactory);
        }

        // Forui FSwitch 轨道与滑块在全矩阵四态（开/关/禁用开/禁用关）× 双端密度下满足对比度底线
        for (final bool touch in const <bool>[true, false]) {
          final FThemeData forui = GemiNekoTheme.buildForui(
            base.copyWith(surfaceMode: mode),
            touch: touch,
            platformBrightness: platform,
          );
          final Color onTrack = forui.switchStyle.trackColor.resolve(
            <FVariant>{FSwitchVariant.selected},
          );
          final Color onThumb = forui.switchStyle.thumbColor.resolve(
            <FVariant>{FSwitchVariant.selected},
          );
          final Color offTrack = forui.switchStyle.trackColor.resolve(
            const <FVariant>{},
          );
          final Color offThumb = forui.switchStyle.thumbColor.resolve(
            const <FVariant>{},
          );
          final Color disOnTrack = forui.switchStyle.trackColor.resolve(
            <FVariant>{FSwitchVariant.selected, FSwitchVariant.disabled},
          );
          final Color disOnThumb = forui.switchStyle.thumbColor.resolve(
            <FVariant>{FSwitchVariant.selected, FSwitchVariant.disabled},
          );
          final Color disOffTrack = forui.switchStyle.trackColor.resolve(
            <FVariant>{FSwitchVariant.disabled},
          );
          final Color disOffThumb = forui.switchStyle.thumbColor.resolve(
            <FVariant>{FSwitchVariant.disabled},
          );
          final List<Color> switchBgs = <Color>[
            semantic.elevatedSurface,
            if (resolvedDark) const Color(0xFF1A1C24),
          ];
          expect(
            GemiNekoTheme.contrastRatio(onThumb, onTrack),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 开启态滑块对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(onTrack, semantic.elevatedSurface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 开启态轨道对比度不足',
          );
          for (final Color bg in switchBgs) {
            expect(
              GemiNekoTheme.contrastRatio(offTrack, bg),
              greaterThanOrEqualTo(3.0),
              reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 关闭态轨道对比度不足',
            );
            expect(
              GemiNekoTheme.contrastRatio(disOffTrack, bg),
              greaterThanOrEqualTo(3.0),
              reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 禁用关闭轨道对比度不足',
            );
            expect(
              GemiNekoTheme.contrastRatio(disOnTrack, bg),
              greaterThanOrEqualTo(3.0),
              reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 禁用开启轨道对比度不足',
            );
          }
          expect(
            GemiNekoTheme.contrastRatio(offThumb, offTrack),
            greaterThanOrEqualTo(3.0),
            reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 关闭态滑块对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(disOffThumb, disOffTrack),
            greaterThanOrEqualTo(3.0),
            reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 禁用关闭滑块对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(disOnThumb, disOnTrack),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${platform.name}/$label/$touch FSwitch 禁用开启滑块对比度不足',
          );
        }

        // 深色播放器 HUD 进度条在任何应用主题下（含浅色极简黑白与自定义纯黑）相对 #1A1C24 与最亮暗玻璃 ≥ 4.5:1
        final Color hudWave = GemiNekoTheme.glassActiveAccent(
          semantic.accent,
          isDark: true,
        );
        for (final Color hudBg in const <Color>[
          Color(0xFF000000),
          Color(0xFF1A1C24),
          Color(0xFF545458),
        ]) {
          expect(
            GemiNekoTheme.contrastRatio(hudWave, hudBg),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${platform.name}/$label HUD 进度条对比度不足',
          );
        }

        // 磨砂玻璃透镜在极端背底（暗色滚入纯白、浅色滚入纯黑）下的实际合成对比度 ≥ 4.5:1
        final Color glassFg = GemiNekoTheme.glassActiveAccent(
          semantic.accent,
          isDark: resolvedDark,
        );
        expect(
          GemiNekoTheme.contrastRatio(
            glassFg,
            resolvedDark ? actualDarkLens : actualLightLens,
          ),
          greaterThanOrEqualTo(4.5),
          reason: '${mode.name}/${platform.name}/$label 磨砂底岛透镜前景色对比度不足',
        );

        for (final Color surface in allSurfaces) {
          expect(
            GemiNekoTheme.contrastRatio(semantic.controlAccent, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/${platform.name}/$label controlAccent 对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(theme.colorScheme.onSurface, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label 主文字在合成表面对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(semantic.mutedText, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label 次级文字在合成表面对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(semantic.readableAccent, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label readableAccent 在合成表面对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(semantic.adShieldSuccess, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label 护盾绿在合成表面对比度不足',
          );
        }

        // Switch & Slider 控件：活动色对卡片 ≥ 4.5:1，滑块拇指对轨道 ≥ 4.5:1，活动轨对非活动轨 ≥ 3.0:1
        final Color switchTrack = theme.switchTheme.trackColor!.resolve(
          const <WidgetState>{WidgetState.selected},
        )!;
        final Color switchThumb = theme.switchTheme.thumbColor!.resolve(
          const <WidgetState>{WidgetState.selected},
        )!;
        final Color sliderActive = theme.sliderTheme.activeTrackColor!;
        final Color sliderInactive = theme.sliderTheme.inactiveTrackColor!;
        expect(
          GemiNekoTheme.contrastRatio(switchThumb, switchTrack),
          greaterThanOrEqualTo(4.5),
          reason: '${mode.name}/$label Switch 滑块与轨道对比度不足',
        );
        for (final Color card in cardSurfaces) {
          expect(
            GemiNekoTheme.contrastRatio(switchTrack, card),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label Switch 活动轨道与卡片对比度不足',
          );
          expect(
            GemiNekoTheme.contrastRatio(sliderActive, card),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name}/$label Slider 活动轨道与卡片对比度不足',
          );
          final Color compositedInactive = GemiNekoTheme.alphaComposite(
            sliderInactive,
            card,
          );
          expect(
            GemiNekoTheme.contrastRatio(sliderActive, compositedInactive),
            greaterThanOrEqualTo(3.0),
            reason: '${mode.name}/$label Slider 活动轨与非活动轨对比度不足',
          );
        }

        // 无勾选 Chip 选中态具备非色彩辨识度（加粗边框 ≥ 4.5:1 + 字重差异 + 文字高对比）
        final BorderSide selectedSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{WidgetState.selected},
        )!;
        final BorderSide idleSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{},
        )!;
        expect(selectedSide.width, greaterThan(idleSide.width));
        expect(
          GemiNekoTheme.contrastRatio(
            selectedSide.color,
            semantic.elevatedSurface,
          ),
          greaterThanOrEqualTo(4.5),
          reason: '${mode.name}/$label Chip 选中边框对比度不足',
        );
        expect(
          theme.chipTheme.secondaryLabelStyle?.fontWeight,
          FontWeight.w600,
        );
        final Color chipSelectedBg = GemiNekoTheme.alphaComposite(
          theme.chipTheme.secondarySelectedColor!,
          semantic.elevatedSurface,
        );
        expect(
          GemiNekoTheme.contrastRatio(
            theme.chipTheme.secondaryLabelStyle!.color!,
            chipSelectedBg,
          ),
          greaterThanOrEqualTo(4.5),
          reason: '${mode.name}/$label Chip 选中标签对比度不足',
        );
      }
    }
  });

  test('三档玻璃质感双向映射、极简银浅色自适应主色及 Forui 主题令牌同步', () {
    const GemiNekoThemeConfig base = GemiNekoThemeConfig();
    expect(base.glassStyle, GemiNekoGlassStyle.liquid);

    final GemiNekoThemeConfig frosted = base.withGlassStyle(
      GemiNekoGlassStyle.frosted,
    );
    expect(frosted.reducedTransparency, isFalse);
    expect(frosted.glassIntensity, closeTo(0.35, 0.001));
    expect(frosted.glassStyle, GemiNekoGlassStyle.frosted);

    final GemiNekoThemeConfig solid = base.withGlassStyle(
      GemiNekoGlassStyle.solid,
    );
    expect(solid.reducedTransparency, isTrue);
    expect(solid.glassIntensity, closeTo(0.0, 0.001));
    expect(solid.glassStyle, GemiNekoGlassStyle.solid);

    final GemiNekoThemeConfig liquid = solid.withGlassStyle(
      GemiNekoGlassStyle.liquid,
    );
    expect(liquid.reducedTransparency, isFalse);
    expect(liquid.glassIntensity, closeTo(0.85, 0.001));
    expect(liquid.glassStyle, GemiNekoGlassStyle.liquid);

    // 同档调用 withGlassStyle 保持原对象，无损保留旧版任意自定义强度
    const GemiNekoThemeConfig legacyLiquid = GemiNekoThemeConfig(
      reducedTransparency: false,
      glassIntensity: 0.62,
    );
    expect(identical(legacyLiquid.withGlassStyle(GemiNekoGlassStyle.liquid), legacyLiquid), isTrue);
    const GemiNekoThemeConfig legacySolid = GemiNekoThemeConfig(
      reducedTransparency: true,
      glassIntensity: 0.72,
    );
    expect(identical(legacySolid.withGlassStyle(GemiNekoGlassStyle.solid), legacySolid), isTrue);

    // 极简黑白在浅色下自动切换墨黑 #18181B 主色并满足 4.5:1 对比度
    const GemiNekoThemeConfig monoLight = GemiNekoThemeConfig(
      presetId: 'mono',
      surfaceMode: GemiNekoSurfaceMode.magazineLight,
    );
    final ThemeData monoTheme = GemiNekoTheme.build(monoLight);
    expect(monoTheme.colorScheme.primary, const Color(0xFF18181B));
    expect(
      GemiNekoTheme.contrastRatio(
        monoTheme.colorScheme.onPrimary,
        monoTheme.colorScheme.primary,
      ),
      greaterThanOrEqualTo(4.5),
    );

    // Forui 主题令牌与四档表面及系统双亮度实时同步
    for (final (GemiNekoSurfaceMode mode, Brightness platform)
        in const <(GemiNekoSurfaceMode, Brightness)>[
          (GemiNekoSurfaceMode.system, Brightness.dark),
          (GemiNekoSurfaceMode.system, Brightness.light),
          (GemiNekoSurfaceMode.tintedDark, Brightness.dark),
          (GemiNekoSurfaceMode.oledBlack, Brightness.dark),
          (GemiNekoSurfaceMode.magazineLight, Brightness.light),
        ]) {
      final FThemeData forui = GemiNekoTheme.buildForui(
        GemiNekoThemeConfig(surfaceMode: mode),
        touch: platform == Brightness.light,
        platformBrightness: platform,
      );
      expect(
        forui.colors.brightness,
        mode.isDarkFor(platform) ? Brightness.dark : Brightness.light,
      );
      if (mode == GemiNekoSurfaceMode.oledBlack) {
        expect(forui.colors.background, const Color(0xFF000000));
      }
      expect(
        GemiNekoTheme.contrastRatio(
          forui.colors.primaryForeground,
          forui.colors.primary,
        ),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('分批导入无显式标识订阅不互相覆盖，且同地址重导保留停用状态', () async {
    final db = AppDatabase.memory();
    addTearDown(() async {
      await db.flush();
      await db.close();
    });
    final ProviderContainer container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    await container.read(localDataProvider.future);
    addTearDown(container.dispose);

    final SubscriptionParseResult first = SubscriptionParser.parseRaw(
      '{"apis":[{"name":"甲站","api":"https://first.example.test/api.php/provide/vod"}]}',
    );
    final SubscriptionParseResult second = SubscriptionParser.parseRaw(
      '{"apis":[{"name":"乙站","api":"https://second.example.test/api.php/provide/vod"}]}',
    );

    final ImportedSourcesController ctrl = container.read(
      importedSourcesProvider.notifier,
    );
    ctrl.importSites(first.sites);
    ctrl.toggleEnabled(first.sites.first.sourceKey);
    ctrl.importSites(second.sites);

    final List<ManagedSource> afterBoth = container.read(
      importedSourcesProvider,
    );
    expect(afterBoth, hasLength(2));
    expect(afterBoth[0].site.name, '甲站');
    expect(afterBoth[0].enabled, isFalse);
    expect(afterBoth[1].site.name, '乙站');
    expect(afterBoth[1].site.sourceKey, isNot(afterBoth[0].site.sourceKey));

    // 同地址改名重导：更新名称并保留原有的停用偏好
    final SubscriptionParseResult renameFirst = SubscriptionParser.parseRaw(
      '{"apis":[{"name":"甲站新名","api":"https://first.example.test/api.php/provide/vod"}]}',
    );
    ctrl.importSites(renameFirst.sites);
    final List<ManagedSource> afterRename = container.read(
      importedSourcesProvider,
    );
    expect(afterRename, hasLength(2));
    expect(afterRename[0].site.name, '甲站新名');
    expect(afterRename[0].enabled, isFalse);
  });
}
