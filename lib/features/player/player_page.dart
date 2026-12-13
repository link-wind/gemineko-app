import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../shared/widgets/ad_shield_switch.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/moon_scene.dart';
import '../../shared/widgets/source_import_sheet.dart';
import '../../shared/widgets/wavy_progress_bar.dart';
import 'player_launch_args.dart';

export 'player_launch_args.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.args});
  final PlayerLaunchArgs? args;
  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage>
    with WidgetsBindingObserver {
  Duration get duration => widget.args?.duration ?? const Duration(minutes: 24);
  void save() {
    final args = widget.args;
    if (args != null) {
      ref
          .read(watchHistoryProvider.notifier)
          .save(args.progress(line - 1, episode, position));
    }
  }

  void changeLine(int number) {
    final args = widget.args!;
    setState(() {
      line = number;
      if (episode > args.lines[line - 1].episodes.length) {
        episode = 1;
        positionNotifier.value = Duration.zero;
      }
    });
    save();
  }

  final ValueNotifier<Duration> positionNotifier = ValueNotifier<Duration>(
    const Duration(minutes: 7, seconds: 12),
  );
  bool playing = false;
  bool holding = false;
  bool turbo = false;
  bool failed = false;
  int episode = 1;
  int line = 1;
  String? selected;
  Timer? timer;
  bool get fast => holding || turbo;
  Duration get position => positionNotifier.value;

  @override
  void initState() {
    super.initState();
    final args = widget.args;
    if (args != null) {
      episode = args.episodeOrdinal;
      line = args.lineIndex + 1;
      positionNotifier.value = args.initialPosition;
      selected = args.detail.sourceKey;
    }
    WidgetsBinding.instance.addObserver(this);
  }

  int _ticksSinceSave = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && playing) {
      play(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    positionNotifier.dispose();
    super.dispose();
  }

  void play(bool value) {
    timer?.cancel();
    if (value && position >= duration) {
      positionNotifier.value = Duration.zero;
      save();
    }
    final bool changed = playing != value;
    if (changed) {
      setState(() => playing = value);
    }
    if (!value) {
      if (changed) save();
      return;
    }
    _ticksSinceSave = 0;
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _ticksSinceSave++;
      final bool shouldPersist = _ticksSinceSave >= 10;
      if (shouldPersist) _ticksSinceSave = 0;
      seek(
        position + Duration(milliseconds: fast ? 1000 : 500),
        persist: shouldPersist,
      );
    });
  }

  void seek(Duration value, {bool persist = true}) {
    positionNotifier.value = Duration(
      milliseconds: value.inMilliseconds.clamp(0, duration.inMilliseconds),
    );
    if (persist) {
      _ticksSinceSave = 0;
      save();
    }
    if (position >= duration && playing) {
      play(false);
    }
  }

  void simulate(bool value) {
    if (value) play(false);
    setState(() => failed = value);
  }

  void recover() {
    simulate(false);
    play(true);
  }

  void exit() {
    if (playing) play(false);
    save();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/discover');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final List<ManagedSource> enabled = ref
        .watch(importedSourcesProvider)
        .where((s) => s.enabled)
        .toList();
    final String? source =
        enabled
            .where((s) => s.site.sourceKey == selected)
            .firstOrNull
            ?.site
            .sourceKey ??
        enabled.firstOrNull?.site.sourceKey;
    final Widget video = stage(enabled, source);
    final Widget controls = panel(enabled, source);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): exit,
        if (!failed) ...{
          const SingleActivator(LogicalKeyboardKey.space): () => play(!playing),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              seek(position + const Duration(seconds: 10)),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              seek(position - const Duration(seconds: 10)),
          const SingleActivator(LogicalKeyboardKey.keyT): () =>
              setState(() => turbo = !turbo),
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: wide
                ? Row(
                    children: [
                      Expanded(flex: 8, child: video),
                      Expanded(flex: 4, child: controls),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      if (box.maxHeight < 440) {
                        return ListView(
                          children: [
                            SizedBox(height: 320, child: video),
                            SizedBox(height: 430, child: controls),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          SizedBox(
                            height: (box.maxHeight * 0.46).clamp(280, 480),
                            child: video,
                          ),
                          Expanded(child: controls),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  Widget stage(List<ManagedSource> enabled, String? source) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          key: const Key('player-screen'),
          onLongPressStart: (_) => setState(() => holding = true),
          onLongPressEnd: (_) => setState(() => holding = false),
          onLongPressCancel: () => setState(() => holding = false),
          child: MoonScene(
            anime: ref.watch(activeChannelProvider) == GemiNekoChannel.anime,
          ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.32, 0.56, 0.82, 1],
                colors: [
                  Colors.black87,
                  Colors.transparent,
                  Colors.transparent,
                  Colors.black87,
                  Colors.black,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 6,
          right: 12,
          top: 6,
          child: GlassPanel(
            blurSigma: 12,
            forceDark: true,
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: exit,
                  icon: Icon(Icons.arrow_back_rounded, color: ink),
                ),
                Expanded(
                  child: Text(
                    widget.args == null
                        ? '交互预览 · 第 $episode 集'
                        : '${widget.args!.detail.title} · ${widget.args!.lines[line - 1].episodes[episode - 1].title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ink, fontWeight: FontWeight.w600),
                  ),
                ),
                if (!failed)
                  MorphIconButton(
                    active: turbo,
                    tooltip: '切换涡轮倍速',
                    foregroundColor: ink,
                    icon: Icons.fast_forward_rounded,
                    onPressed: () => setState(() => turbo = !turbo),
                  ),
              ],
            ),
          ),
        ),
        if (!failed) ...[
          Align(
            alignment: const Alignment(0, -0.45),
            child: IgnorePointer(
              child: AnimatedScale(
                scale: fast ? 1 : 0,
                duration: GemiNekoMotion.fast,
                curve: GemiNekoMotion.springOvershoot,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: context.gemiColors.accent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    '2.0x 涡轮倍速',
                    style: TextStyle(
                      color: context.gemiColors.accentForeground,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 6,
            child: GlassPanel(
              blurSigma: 12,
              forceDark: true,
              child: ValueListenableBuilder<Duration>(
                valueListenable: positionNotifier,
                builder: (BuildContext context, Duration pos, Widget? _) {
                  return Column(
                    children: [
                      WavyProgressBar(
                        value: pos.inMilliseconds / duration.inMilliseconds,
                        duration: duration,
                        isPlaying: playing,
                        onChanged: (value) =>
                            seek(duration * value, persist: false),
                        onChangeEnd: (value) =>
                            seek(duration * value, persist: true),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: playing ? '暂停' : '播放',
                            icon: Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: ink,
                              size: 30,
                            ),
                            onPressed: () => play(!playing),
                          ),
                          Expanded(
                            child: Text(
                              '${playbackTime(pos)} / ${playbackTime(duration)}',
                              style: TextStyle(color: ink),
                            ),
                          ),
                          Text(
                            '长按加速',
                            style: TextStyle(color: ink, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ] else
          Positioned.fill(
            top: 56,
            child: ColoredBox(
              color: context.gemiColors.canvas.withValues(alpha: 0.95),
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '清单请求超时（模拟）',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        children: [
                          FilledButton(
                            onPressed: () {
                              line = line == 1 ? 2 : 1;
                              recover();
                            },
                            child: const Text('切换下一线路'),
                          ),
                          TextButton(
                            onPressed: () {
                              if (enabled.length < 2) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('暂无其他已启用片源，请先导入或在设置中启用。'),
                                  ),
                                );
                                return;
                              }
                              final int i = enabled.indexWhere(
                                (s) => s.site.sourceKey == source,
                              );
                              selected = enabled[(i + 1) % enabled.length]
                                  .site
                                  .sourceKey;
                              recover();
                            },
                            child: const Text('切换其他片源'),
                          ),
                          TextButton(
                            onPressed: () {
                              ref
                                  .read(playerPrefsProvider.notifier)
                                  .toggleHlsAdClean(false);
                              recover();
                            },
                            child: const Text('直连原流重试'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget panel(List<ManagedSource> enabled, String? source) {
    final args = widget.args;
    final episodes = args?.lines[line - 1].episodes;
    final kind = episodes?[episode - 1].kind;
    final TextStyle? heading = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.bold);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Text(args?.lines[line - 1].name ?? '线路 $line', style: heading),
            const AdShieldSwitch(),
          ],
        ),
        if (args != null) ...[
          Text(
            '${kind == "embed" ? "Embed" : kind!.toUpperCase()} · 已解析地址，当前仅预览交互与进度',
          ),
          const Text('时长为模拟值，清洗开关仅保存偏好，尚未接入实播。'),
          Wrap(
            spacing: 8,
            children: [
              for (final (i, l) in args.lines.indexed)
                ChoiceChip(
                  label: Text(l.name),
                  selected: line == i + 1,
                  onSelected: (_) => changeLine(i + 1),
                ),
            ],
          ),
        ] else
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('模拟流异常'),
            value: failed,
            onChanged: simulate,
          ),
        const Divider(),
        Text('选集', style: heading),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int i = 1; i <= (episodes?.length ?? 12); i++)
              Semantics(
                selected: episode == i,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () {
                    positionNotifier.value = Duration.zero;
                    setState(() {
                      episode = i;
                      failed = false;
                    });
                    save();
                    play(true);
                  },
                  child: AnimatedContainer(
                    duration: GemiNekoMotion.fast,
                    curve: GemiNekoMotion.springOvershoot,
                    width: args == null ? 49 : 86,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: episode == i
                          ? context.gemiColors.accent
                          : context.gemiColors.subtleSurface,
                      borderRadius: BorderRadius.circular(
                        episode == i ? 13 : 23,
                      ),
                    ),
                    child: Text(
                      episodes?[i - 1].title ?? i.toString().padLeft(2, '0'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: episode == i
                            ? context.gemiColors.accentForeground
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (args == null) ...[
          Text('切换片源', style: heading),
          if (enabled.isEmpty) const Text('暂无已启用的外部片源。'),
          Wrap(
            spacing: 8,
            children: [
              for (final ManagedSource s in enabled)
                ChoiceChip(
                  label: Text(s.site.name, overflow: TextOverflow.ellipsis),
                  selected: source == s.site.sourceKey,
                  onSelected: (_) {
                    setState(() => selected = s.site.sourceKey);
                    if (failed) recover();
                  },
                ),
              TextButton.icon(
                onPressed: () async {
                  if (playing) play(false);
                  await showSourceImportSheet(context);
                },
                icon: const Icon(Icons.add),
                label: const Text('导入订阅'),
              ),
            ],
          ),
          const Text('仅模拟播放和清单清洗状态，不访问外部网络。'),
        ],
      ],
    );
  }
}
