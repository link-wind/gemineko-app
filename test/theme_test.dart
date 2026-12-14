import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('八种情绪色分别注入 Material 和语义色', () {
    const Map<String, int> seeds = {
      'cyan': 0xff00b4f0,
      'crimson': 0xfff43f5e,
      'violet': 0xff9b7bff,
      'emerald': 0xff10d492,
      'amber': 0xfff5a623,
      'sakura': 0xfffb6f92,
      'lime': 0xffb4f02e,
      'mono': 0xff94a3b8,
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
      expect(theme.colorScheme.primary.toARGB32(), entry.value);
      expect(
        theme.extension<GemiNekoSemanticColors>()!.accent,
        Color(entry.value),
      );
      expect(theme.scaffoldBackgroundColor, config.preset.tintedDarkCanvas);
    }
  });
  test('染色、OLED 纯黑、杂志浅色分别使用正确画布和亮度', () {
    expect(GemiNekoSurfaceMode.values, hasLength(3));
    for (final GemiNekoSurfaceMode mode in GemiNekoSurfaceMode.values) {
      final ThemeData theme = GemiNekoTheme.build(
        GemiNekoThemeConfig(surfaceMode: mode),
      );
      expect(
        theme.scaffoldBackgroundColor.toARGB32(),
        [0xff09111a, 0xff000000, 0xfff3f7fa][mode.index],
      );
      expect(
        theme.brightness,
        mode.isDark ? Brightness.dark : Brightness.light,
      );
    }
  });
  test('频道随动优先于自定义，关闭后恢复自定义颜色', () {
    const GemiNekoThemeConfig custom = GemiNekoThemeConfig(
      presetId: 'custom',
      customColorValue: 0xff123456,
    );
    expect(
      GemiNekoChannel.values.map((channel) => channel.accentColor),
      const [Color(0xfff43f5e), Color(0xff00b4f0), Color(0xfff5a623)],
    );
    for (final GemiNekoChannel channel in GemiNekoChannel.values) {
      expect(
        GemiNekoTheme.build(
          custom.copyWith(followChannelAccent: true),
          activeChannel: channel,
        ).colorScheme.primary,
        channel.accentColor,
      );
      expect(
        GemiNekoTheme.build(custom, activeChannel: channel).colorScheme.primary,
        const Color(0xff123456),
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

    // 杂志浅色模式下护盾成功色与 readableAccent 对浅色画布同样满足 4.5:1
    for (final GemiNekoMoodPreset preset in GemiNekoTheme.moodPresets) {
      final ThemeData lightTheme = GemiNekoTheme.build(
        GemiNekoThemeConfig(
          presetId: preset.id,
          surfaceMode: GemiNekoSurfaceMode.magazineLight,
        ),
      );
      final GemiNekoSemanticColors semantic = lightTheme
          .extension<GemiNekoSemanticColors>()!;
      expect(
        GemiNekoTheme.contrastRatio(semantic.adShieldSuccess, semantic.canvas),
        greaterThanOrEqualTo(4.5),
        reason: '浅色画布 ${preset.id} 下护盾绿对比度不足',
      );
      expect(
        GemiNekoTheme.contrastRatio(semantic.readableAccent, semantic.canvas),
        greaterThanOrEqualTo(4.5),
        reason: '浅色画布 ${preset.id} 下 readableAccent 对比度不足',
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
