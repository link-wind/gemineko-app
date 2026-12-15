import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('八种双色情绪预设分别注入 Material 和语义色', () {
    const Map<String, int> seeds = {
      'cyan': 0xff38bdf8,
      'crimson': 0xfff0526e,
      'violet': 0xffa78bfa,
      'emerald': 0xff34d399,
      'amber': 0xfff2aa3a,
      'sakura': 0xfff472b6,
      'lime': 0xffa3e635,
      'mono': 0xffcbd5e1,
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
      // 色球双色渐变两端均保证勾选图标对比度 ≥ 4.5:1
      final Color swatchFg = GemiNekoTheme.contrastForeground(
        config.preset.seedColor,
      );
      final Color swatchTail = GemiNekoTheme.swatchSecondaryColor(
        config.preset,
      );
      expect(
        GemiNekoTheme.contrastRatio(swatchTail, swatchFg),
        greaterThanOrEqualTo(4.5),
        reason: '预设 ${entry.key} 双色球尾端对比度不足',
      );
    }
  });
  test('染色、OLED 纯黑、杂志浅色分别使用正确画布和亮度', () {
    expect(GemiNekoSurfaceMode.values, hasLength(3));
    expect(GemiNekoBackgroundStyle.values, hasLength(3));
    for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values) {
      final ThemeData theme = GemiNekoTheme.build(
        GemiNekoThemeConfig(surfaceMode: mode),
      );
      expect(
        theme.scaffoldBackgroundColor.toARGB32(),
        [0xff0b0f17, 0xff000000, 0xffeff4f9][mode.index],
      );
      expect(
        theme.brightness,
        mode.isDark ? Brightness.dark : Brightness.light,
      );
    }
  });
  test('频道随动优先于自定义，关闭后恢复自定义颜色与衍生伴生光', () {
    const GemiNekoThemeConfig custom = GemiNekoThemeConfig(
      presetId: 'custom',
      customColorValue: 0xff123456,
    );
    expect(
      GemiNekoChannel.values.map((channel) => channel.accentColor),
      const [Color(0xfff0526e), Color(0xff38bdf8), Color(0xfff2aa3a)],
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
            Color(0xFF767676),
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

    for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values) {
      for (final (String label, GemiNekoThemeConfig base) in matrix) {
        final ThemeData theme = GemiNekoTheme.build(
          base.copyWith(surfaceMode: mode),
        );
        final GemiNekoSemanticColors semantic = theme
            .extension<GemiNekoSemanticColors>()!;
        final bool isOled = mode == GemiNekoSurfaceMode.oledBlack;
        final List<Color> ambientPeaks = isOled
            ? const <Color>[]
            : GemiNekoTheme.worstAmbientCanvases(
                canvas: semantic.canvas,
                primary: semantic.accent,
                secondary: semantic.secondaryGlow,
                isDark: mode.isDark,
              );
        final List<Color> cardSurfaces = <Color>[
          semantic.elevatedSurface,
          if (!isOled)
            for (final Color bg in <Color>[semantic.canvas, ...ambientPeaks])
              GemiNekoTheme.alphaComposite(semantic.surfaceTint, bg),
        ];
        final List<Color> allSurfaces = <Color>[
          semantic.canvas,
          ...ambientPeaks,
          ...cardSurfaces,
        ];

        for (final Color surface in allSurfaces) {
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
          FontWeight.w800,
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
