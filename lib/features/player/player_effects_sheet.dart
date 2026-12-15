import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/anime4k_preset.dart';
import '../../core/danmaku/danmaku_model.dart';
import '../../core/danmaku/danmaku_parser.dart';
import '../../shared/widgets/gemi_surfaces.dart';

Future<void> showAnime4kSheet(
  BuildContext context, {
  bool preview = false,
  Anime4kPreset? appliedPreset,
  String? warning,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 560),
  showDragHandle: true,
  builder: (context) => Consumer(
    builder: (context, ref, _) {
      final current = ref.watch(playerPrefsProvider).anime4kPreset;
      final bool mismatched =
          !preview && appliedPreset != null && appliedPreset != current;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Anime4K 超清', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                '${preview ? '离线预览仅保存偏好，实播时生效。' : '当前实际生效：${(appliedPreset ?? current).label}。'}建议手机先用模式 A，模式 C 更耗电，卡顿时请降低档位。',
              ),
              if (!preview && (warning != null || mismatched)) ...[
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          warning ?? '当前超清预设尚未生效，已回退为原生画面。',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () {
                                ref
                                    .read(playerPrefsProvider.notifier)
                                    .setAnime4kPreset(Anime4kPreset.off);
                                Navigator.pop(context);
                              },
                              child: const Text('关闭超清'),
                            ),
                            if (current != Anime4kPreset.modeA &&
                                current != Anime4kPreset.off)
                              TextButton(
                                onPressed: () {
                                  ref
                                      .read(playerPrefsProvider.notifier)
                                      .setAnime4kPreset(Anime4kPreset.modeA);
                                  Navigator.pop(context);
                                },
                                child: const Text('降级至模式 A'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              for (final preset in Anime4kPreset.values)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  selected: preset == current,
                  selectedTileColor: context.gemiColors.subtleSurface,
                  selectedColor: context.gemiColors.readableAccent,
                  title: Text(preset.label),
                  trailing: preset == current
                      ? const Icon(FLucideIcons.check, size: 16)
                      : null,
                  onTap: () {
                    ref
                        .read(playerPrefsProvider.notifier)
                        .setAnime4kPreset(preset);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
      );
    },
  ),
);

typedef DanmakuLoader = void Function(List<DanmakuItem> items, bool demo);
Future<void> showDanmakuSheet(
  BuildContext context, {
  Duration Function()? position,
  bool preview = false,
  DanmakuLoader? onLoad,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 560),
  showDragHandle: true,
  builder: (context) => _DanmakuSheet(position, preview, onLoad),
);

class _DanmakuSheet extends ConsumerStatefulWidget {
  const _DanmakuSheet(this.position, this.preview, this.onLoad);
  final Duration Function()? position;
  final bool preview;
  final DanmakuLoader? onLoad;
  @override
  ConsumerState<_DanmakuSheet> createState() => _SheetState();
}

class _SheetState extends ConsumerState<_DanmakuSheet> {
  final input = TextEditingController(), keyword = TextEditingController();
  String? error, keywordError;
  @override
  void dispose() {
    input.dispose();
    keyword.dispose();
    super.dispose();
  }

  void load(List<DanmakuItem> items, {bool demo = false}) {
    if (items.isNotEmpty) {
      final config = ref.read(playerPrefsProvider).danmaku;
      if (!config.enabled) {
        ref
            .read(playerPrefsProvider.notifier)
            .setDanmaku(config.copyWith(enabled: true));
      }
    }
    widget.onLoad!(items, demo);
    Navigator.pop(context);
  }

  void demo() {
    const words = ['前方高能', '画质真清晰', '这个转场好漂亮', '再看一遍', '今晚的月色真美', '好喜欢这一幕'];
    final start = max(0.0, widget.position!().inMilliseconds / 1000 - 2);
    load([
      for (int i = 0; i < 120; i++)
        DanmakuItem(
          timeSec: start + i * .65,
          text: words[i % words.length],
          type: i % 11 == 8
              ? DanmakuType.bottom
              : i % 11 == 6
              ? DanmakuType.top
              : DanmakuType.scroll,
          colorValue: const [0xffffff, 0xffdc86, 0x90edff][i % 3],
        ),
    ], demo: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(playerPrefsProvider).danmaku;
    final save = ref.read(playerPrefsProvider.notifier).setDanmaku;
    void add() {
      final word = keyword.text.trim();
      if (word.isEmpty) return;
      if (c.blockKeywords.length >= DanmakuConfig.maxWords ||
          word.runes.length > DanmakuConfig.maxWordLength) {
        setState(() => keywordError = '屏蔽词最多 50 条，每条最多 40 字');
        return;
      }
      setState(() => keywordError = null);
      save(c.copyWith(blockKeywords: [...c.blockKeywords, word]));
      keyword.clear();
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '弹幕设置',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: '完成',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(FLucideIcons.x, size: 18),
                ),
              ],
            ),
            GemiSwitchTile(
              icon: FLucideIcons.captions,
              title: '显示弹幕',
              value: c.enabled,
              onChanged: (v) => save(c.copyWith(enabled: v)),
            ),
            if (widget.onLoad != null) ...[
              const SizedBox(height: 8),
              TextField(
                controller: input,
                minLines: 1,
                maxLines: 3,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '粘贴 XML / JSON 弹幕',
                  errorText: error,
                  errorMaxLines: 3,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () {
                      try {
                        load(DanmakuParser.parseRaw(input.text));
                      } on FormatException catch (e) {
                        setState(() => error = e.message);
                      }
                    },
                    child: const Text('载入弹幕'),
                  ),
                  if (widget.preview)
                    OutlinedButton(
                      onPressed: demo,
                      child: const Text('载入演示弹幕'),
                    ),
                  TextButton(
                    onPressed: () => load(const []),
                    child: const Text('清空当前弹幕'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              '透明度  ${(c.opacity * 100).round()}%',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Slider(
              value: c.opacity,
              min: .2,
              max: 1,
              divisions: 16,
              onChanged: (v) => save(c.copyWith(opacity: v)),
            ),
            const SizedBox(height: 6),
            Text(
              '字号  ${c.fontSize.round()}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Slider(
              value: c.fontSize,
              min: 12,
              max: 28,
              divisions: 16,
              onChanged: (v) => save(c.copyWith(fontSize: v)),
            ),
            const SizedBox(height: 8),
            Text(
              '显示区域  ${(c.areaRatio * 100).round()}%',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final ratio in [.25, .5, .75, 1.0])
                  GemiFilterPill(
                    label: '${(ratio * 100).round()}%',
                    selected: c.areaRatio == ratio,
                    onTap: () => save(c.copyWith(areaRatio: ratio)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('滚动速度', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (name, seconds) in const [
                  ('慢', 12.0),
                  ('中', 8.0),
                  ('快', 5.0),
                ])
                  GemiFilterPill(
                    label: name,
                    selected: c.speedSec == seconds,
                    onTap: () => save(c.copyWith(speedSec: seconds)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('可见弹幕类型', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                GemiFilterPill(
                  label: '滚动',
                  selected: c.showScroll,
                  onTap: () => save(c.copyWith(showScroll: !c.showScroll)),
                ),
                GemiFilterPill(
                  label: '顶部',
                  selected: c.showTop,
                  onTap: () => save(c.copyWith(showTop: !c.showTop)),
                ),
                GemiFilterPill(
                  label: '底部',
                  selected: c.showBottom,
                  onTap: () => save(c.copyWith(showBottom: !c.showBottom)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: keyword,
              onSubmitted: (_) => add(),
              decoration: InputDecoration(
                labelText: '屏蔽词',
                helperText: '最多 50 条，每条最多 40 字',
                errorText: keywordError,
                suffixIcon: IconButton(
                  tooltip: '添加屏蔽词',
                  onPressed: add,
                  icon: const Icon(FLucideIcons.plus, size: 17),
                ),
              ),
            ),
            if (c.blockKeywords.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final word in c.blockKeywords)
                    InputChip(
                      label: Text(word, overflow: TextOverflow.ellipsis),
                      onDeleted: () => save(
                        c.copyWith(
                          blockKeywords: [...c.blockKeywords]..remove(word),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
