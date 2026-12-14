part of 'player_page.dart';

class _PlayerStage extends StatefulWidget {
  const _PlayerStage({
    super.key,
    required this.page,
    required this.config,
    required this.skip,
  });
  final _PlayerPageState page;
  final int skip;
  final DanmakuConfig config;
  @override
  State<_PlayerStage> createState() => _PlayerStageState();
}

class _PlayerStageState extends State<_PlayerStage> {
  _PlayerPageState get p => widget.page;
  Timer? hide;
  bool visible = true, right = false;
  double brightness = 1;
  Duration? preview;
  String? hint;
  late Duration origin;
  double delta = 0;
  bool wasPlaying = false;
  int generation = -1;

  bool get _activelyPlaying =>
      p.playing &&
      !p.buffering &&
      (p.args == null || p.session?.confirmed == true);

  @override
  void didUpdateWidget(_PlayerStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (generation != p.generation || _activelyPlaying != wasPlaying) {
      generation = p.generation;
      wasPlaying = _activelyPlaying;
      visible = true;
      preview = null;
      hint = null;
      scheduleHide();
    }
  }

  void scheduleHide() {
    hide?.cancel();
    if (visible && _activelyPlaying && preview == null && !p.holding) {
      hide = Timer(
        const Duration(seconds: 4),
        () => setState(() => visible = false),
      );
    }
  }

  @override
  void dispose() {
    hide?.cancel();
    super.dispose();
  }

  void finishGesture({bool commit = true}) {
    if (commit && preview != null) p.seek(preview!);
    setState(() {
      preview = null;
      hint = null;
    });
    scheduleHide();
  }

  Widget capsule(String label) => GlassPanel(
    forceDark: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final engine = p.session?.engine;
    final interactive = !p.failed && !p.locked;
    final hud = visible && !p.locked;
    final scene = p.args == null
        ? MoonScene(
            anime: p.ref.read(activeChannelProvider) == GemiNekoChannel.anime,
          )
        : engine == null
        ? const ColoredBox(color: Colors.black)
        : KeyedSubtree(
            key: ObjectKey(engine),
            child: engine.buildVideoView(context),
          );
    return Listener(
      onPointerDown: (_) => hide?.cancel(),
      onPointerUp: (_) => scheduleHide(),
      onPointerCancel: (_) => scheduleHide(),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: const Key('player-screen'),
              behavior: HitTestBehavior.opaque,
              onTap: !interactive
                  ? null
                  : () {
                      setState(() => visible = !visible);
                      scheduleHide();
                    },
              onDoubleTap: !interactive ? null : () => p.play(!p.playing),
              onLongPressStart: !interactive ? null : (_) => p.hold(true),
              onLongPressEnd: !interactive
                  ? null
                  : (_) {
                      p.hold(false);
                      scheduleHide();
                    },
              onLongPressCancel: !interactive ? null : () => p.hold(false),
              onHorizontalDragStart: !interactive
                  ? null
                  : (_) {
                      origin = p.position;
                      delta = 0;
                    },
              onHorizontalDragUpdate: !interactive
                  ? null
                  : (details) {
                      delta += details.delta.dx;
                      setState(() {
                        preview = p.bound(
                          origin +
                              Duration(
                                milliseconds: (delta / box.maxWidth * 120000)
                                    .round(),
                              ),
                        );
                        hint =
                            '${delta >= 0 ? "快进" : "快退"}  ${playbackTime(preview!)}';
                      });
                    },
              onHorizontalDragEnd: !interactive ? null : (_) => finishGesture(),
              onHorizontalDragCancel: !interactive
                  ? null
                  : () => finishGesture(commit: false),
              onVerticalDragStart: !interactive
                  ? null
                  : (d) => right = d.localPosition.dx >= box.maxWidth / 2,
              onVerticalDragUpdate: !interactive
                  ? null
                  : (d) {
                      final change = -d.delta.dy / box.maxHeight;
                      if (right) {
                        p.setVolume(p.volume + change * 100);
                      } else {
                        brightness = (brightness + change).clamp(.35, 1);
                      }
                      setState(
                        () => hint = right
                            ? '音量 ${p.volume.round()}%'
                            : '亮度 ${(brightness * 100).round()}%',
                      );
                    },
              onVerticalDragEnd: !interactive ? null : (_) => finishGesture(),
              onVerticalDragCancel: !interactive
                  ? null
                  : () => finishGesture(commit: false),
              child: IgnorePointer(child: scene),
            ),
            IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 1 - brightness),
              ),
            ),
            if (widget.config.enabled && p.danmaku.isNotEmpty && !p.failed)
              DanmakuOverlay(
                items: p.danmaku,
                position: p.danmakuClock,
                config: widget.config,
                playing: p.playing && !p.buffering,
                rate: p.rate,
              ),
            if (hud)
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, .3, .6, 1],
                      colors: [
                        Colors.black87,
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black87,
                      ],
                    ),
                  ),
                ),
              ),
            if (p.buffering && !p.failed)
              const IgnorePointer(
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            if (hud || p.failed)
              Positioned(top: 6, left: 6, right: 12, child: top()),
            if (p.failed)
              Positioned.fill(top: 60, child: failure())
            else ...[
              if (p.locked)
                Positioned(
                  right: 10,
                  top: 12,
                  child: GlassPanel(
                    forceDark: true,
                    child: IconButton(
                      tooltip: '解锁',
                      onPressed: () {
                        p.toggleLock();
                        setState(() => visible = true);
                        scheduleHide();
                      },
                      icon: const Icon(Icons.lock, color: Colors.white),
                    ),
                  ),
                ),
              if (hud)
                Positioned(left: 18, right: 18, bottom: 6, child: bottom()),
              if (widget.skip > 0 && !p.locked)
                Positioned(
                  left: 12,
                  bottom: hud ? 116 : 12,
                  child: ValueListenableBuilder(
                    valueListenable: p.clock,
                    builder: (_, time, _) {
                      final end = Duration(seconds: widget.skip);
                      if (time.position >= end) return const SizedBox.shrink();
                      return GestureDetector(
                        onTap: () => p.seek(end),
                        child: capsule('跳过片头 +${widget.skip}s'),
                      );
                    },
                  ),
                ),
              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, -.4),
                  child: AnimatedSwitcher(
                    duration: GemiNekoMotion.fast,
                    switchInCurve: GemiNekoMotion.springOvershoot,
                    switchOutCurve: GemiNekoMotion.smoothOut,
                    child: p.rate == 2
                        ? AnimatedScale(
                            key: const ValueKey<String>('turbo-2x'),
                            scale: 1,
                            duration: GemiNekoMotion.fast,
                            curve: GemiNekoMotion.springOvershoot,
                            child: capsule('2.0x 涡轮倍速'),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey<String>('turbo-idle'),
                          ),
                  ),
                ),
              ),
              if (hint != null)
                IgnorePointer(child: Center(child: capsule(hint!))),
            ],
          ],
        ),
      ),
    );
  }

  Widget top() => GlassPanel(
    forceDark: true,
    child: Row(
      children: [
        IconButton(
          tooltip: '返回',
          onPressed: p.exit,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        ),
        Expanded(
          child: Text(
            p.args == null
                ? '交互预览 · 第 ${p.episode} 集'
                : '${p.args!.detail.title} · ${p.current!.title}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (!p.failed) ...[
          IconButton(
            tooltip: widget.config.enabled ? '关闭弹幕' : '弹幕',
            onPressed: p.toggleDanmaku,
            icon: Icon(
              widget.config.enabled ? Icons.subtitles : Icons.subtitles_off,
              color: Colors.white,
            ),
          ),
          IconButton(
            tooltip: '弹幕设置',
            onPressed: p.editDanmaku,
            icon: const Icon(Icons.tune, color: Colors.white),
          ),
        ],
        if (!p.failed)
          IconButton(
            tooltip: '锁屏',
            onPressed: p.toggleLock,
            icon: const Icon(Icons.lock_open, color: Colors.white),
          ),
        IconButton(
          tooltip: p.fullscreen ? '退出剧场全屏' : '剧场全屏',
          onPressed: p.toggleFullscreen,
          icon: Icon(
            p.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );

  Widget bottom() => GlassPanel(
    forceDark: true,
    child: ValueListenableBuilder(
      valueListenable: p.clock,
      builder: (_, time, _) {
        final pos = preview ?? time.position;
        final duration = time.duration;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IgnorePointer(
              ignoring: duration == Duration.zero,
              child: WavyProgressBar(
                value: duration.inMilliseconds == 0
                    ? 0
                    : pos.inMilliseconds / duration.inMilliseconds,
                duration: duration,
                isPlaying: _activelyPlaying,
                onChanged: (v) => setState(() => preview = duration * v),
                onChangeEnd: (v) {
                  preview = duration * v;
                  finishGesture();
                },
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: p.playing ? '暂停' : '播放',
                  onPressed: () => p.play(!p.playing),
                  icon: Icon(
                    p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${playbackTime(pos)} / ${playbackTime(duration)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => showAnime4kSheet(
                    context,
                    preview: p.args == null,
                    appliedPreset: p.args == null ? null : p.appliedAnime4k,
                    warning: p.anime4kWarning,
                  ),
                  child: Text(
                    '超清',
                    style: p.anime4kWarning != null
                        ? const TextStyle(color: Color(0xFFFFB74D))
                        : null,
                  ),
                ),
                IconButton(
                  tooltip: p.volume == 0 ? '取消静音' : '静音',
                  onPressed: p.mute,
                  icon: Icon(
                    p.volume == 0 ? Icons.volume_off : Icons.volume_up,
                    color: Colors.white,
                  ),
                ),
                if (MediaQuery.sizeOf(context).width >= 840)
                  SizedBox(
                    width: 110,
                    child: Slider(
                      activeColor: Colors.white,
                      value: p.volume,
                      max: 100,
                      onChanged: p.setVolume,
                    ),
                  ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () {
                    const rates = [.75, 1.0, 1.25, 1.5, 2.0];
                    p.setSpeed(
                      rates[(rates.indexOf(p.speed) + 1) % rates.length],
                    );
                  },
                  child: Text(
                    '${p.rate}x',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget failure() => ColoredBox(
    color: Colors.black87,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              p.error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              children: [
                if (p.args != null)
                  TextButton(
                    onPressed: () => p.open(),
                    child: const Text(
                      '重试',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white24,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: p.nextLine,
                  child: const Text('切换下一线路'),
                ),
                TextButton(
                  onPressed: p.nextSource,
                  child: const Text(
                    '切换其他片源',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                if (!p.policyBlocked)
                  TextButton(
                    onPressed: p.directRetry,
                    child: const Text(
                      '直连原流重试',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
