part of 'player_page.dart';

class _GestureFeedback {
  const _GestureFeedback({
    required this.icon,
    required this.label,
    this.progress,
  });

  final IconData icon;
  final String label;
  final double? progress;
}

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
  Timer? _flashTimer;
  bool visible = true, right = false;
  late Duration origin;
  double delta = 0;
  bool wasPlaying = false;
  int generation = -1;
  Offset? _lastDoubleTapPos;

  final ValueNotifier<double> _brightness = ValueNotifier<double>(1.0);
  final ValueNotifier<Duration?> _seekPreview = ValueNotifier<Duration?>(null);
  final ValueNotifier<_GestureFeedback?> _gestureFeedback =
      ValueNotifier<_GestureFeedback?>(null);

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
      _seekPreview.value = null;
      _gestureFeedback.value = null;
      scheduleHide();
    }
  }

  void scheduleHide() {
    hide?.cancel();
    if (visible &&
        _activelyPlaying &&
        _seekPreview.value == null &&
        !p.holding) {
      hide = Timer(const Duration(milliseconds: 3500), () {
        if (mounted) setState(() => visible = false);
      });
    }
  }

  void _flashGesture(_GestureFeedback feedback) {
    _flashTimer?.cancel();
    _gestureFeedback.value = feedback;
    _flashTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted && _seekPreview.value == null) {
        _gestureFeedback.value = null;
      }
    });
  }

  @override
  void dispose() {
    hide?.cancel();
    _flashTimer?.cancel();
    _brightness.dispose();
    _seekPreview.dispose();
    _gestureFeedback.dispose();
    super.dispose();
  }

  void finishGesture({bool commit = true}) {
    final Duration? preview = _seekPreview.value;
    if (commit && preview != null) p.seek(preview);
    _seekPreview.value = null;
    _gestureFeedback.value = null;
    scheduleHide();
  }

  Widget capsule(String label, {IconData? icon, double? progress}) =>
      GlassPanel(
        forceDark: true,
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: Colors.white),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontFeatures: <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
              if (progress != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: 112,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 3.5,
                      backgroundColor: Colors.white24,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final engine = p.session?.engine;
    final interactive = !p.failed && !p.locked;
    final hud = visible && !p.locked;
    final Duration hudDuration = GemiNekoMotion.resolve(
      context,
      GemiNekoMotion.fast,
    );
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
        builder: (context, box) {
          final bool compact = box.maxHeight < 340;
          return Stack(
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
                onDoubleTapDown: !interactive
                    ? null
                    : (TapDownDetails d) => _lastDoubleTapPos = d.localPosition,
                onDoubleTap: !interactive
                    ? null
                    : () {
                        final double? dx = _lastDoubleTapPos?.dx;
                        if (dx != null && dx < box.maxWidth * 0.30) {
                          p.seek(p.position - const Duration(seconds: 10));
                          _flashGesture(
                            const _GestureFeedback(
                              icon: Icons.fast_rewind_rounded,
                              label: '快退 10s',
                            ),
                          );
                        } else if (dx != null && dx > box.maxWidth * 0.70) {
                          p.seek(p.position + const Duration(seconds: 10));
                          _flashGesture(
                            const _GestureFeedback(
                              icon: Icons.fast_forward_rounded,
                              label: '快进 10s',
                            ),
                          );
                        } else {
                          p.play(!p.playing);
                        }
                      },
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
                        _flashTimer?.cancel();
                        origin = p.position;
                        delta = 0;
                      },
                onHorizontalDragUpdate: !interactive
                    ? null
                    : (details) {
                        delta += details.delta.dx;
                        final double totalMs = p.duration.inMilliseconds
                            .toDouble();
                        final double spanMs = totalMs > 0
                            ? (totalMs * 0.35).clamp(60000.0, 240000.0)
                            : 120000.0;
                        final Duration next = p.bound(
                          origin +
                              Duration(
                                milliseconds: (delta / box.maxWidth * spanMs)
                                    .round(),
                              ),
                        );
                        _seekPreview.value = next;
                        _gestureFeedback.value = _GestureFeedback(
                          icon: delta >= 0
                              ? Icons.fast_forward_rounded
                              : Icons.fast_rewind_rounded,
                          label:
                              '${delta >= 0 ? "快进" : "快退"}  ${playbackTime(next)}',
                          progress: totalMs > 0
                              ? next.inMilliseconds / totalMs
                              : null,
                        );
                      },
                onHorizontalDragEnd: !interactive
                    ? null
                    : (_) => finishGesture(),
                onHorizontalDragCancel: !interactive
                    ? null
                    : () => finishGesture(commit: false),
                onVerticalDragStart: !interactive
                    ? null
                    : (d) {
                        _flashTimer?.cancel();
                        right = d.localPosition.dx >= box.maxWidth / 2;
                      },
                onVerticalDragUpdate: !interactive
                    ? null
                    : (d) {
                        final change = -d.delta.dy / box.maxHeight;
                        if (right) {
                          p.setVolume(p.volume + change * 100);
                          final double vol = p.volume;
                          _gestureFeedback.value = _GestureFeedback(
                            icon: vol <= 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            label: '音量 ${vol.round()}%',
                            progress: vol / 100.0,
                          );
                        } else {
                          final double nextBrightness =
                              (_brightness.value + change).clamp(0.35, 1.0);
                          _brightness.value = nextBrightness;
                          _gestureFeedback.value = _GestureFeedback(
                            icon: Icons.brightness_6_rounded,
                            label: '亮度 ${(nextBrightness * 100).round()}%',
                            progress: (nextBrightness - 0.35) / 0.65,
                          );
                        }
                      },
                onVerticalDragEnd: !interactive ? null : (_) => finishGesture(),
                onVerticalDragCancel: !interactive
                    ? null
                    : () => finishGesture(commit: false),
                child: IgnorePointer(child: scene),
              ),
              IgnorePointer(
                child: ValueListenableBuilder<double>(
                  valueListenable: _brightness,
                  builder: (_, double b, _) =>
                      ColoredBox(color: Colors.black.withValues(alpha: 1 - b)),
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
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: hud ? 1.0 : 0.0,
                  duration: hudDuration,
                  curve: GemiNekoMotion.smoothOut,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, .28, .65, 1],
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
              ),
              if (p.buffering && !p.failed)
                const IgnorePointer(
                  child: Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                ),
              Positioned(
                top: compact ? 4 : 6,
                left: compact ? 6 : 8,
                right: compact ? 8 : 12,
                child: AnimatedSwitcher(
                  duration: hudDuration,
                  reverseDuration: GemiNekoMotion.resolve(
                    context,
                    const Duration(milliseconds: 90),
                  ),
                  switchInCurve: GemiNekoMotion.smoothOut,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, -0.22),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                  child: (hud || p.failed)
                      ? KeyedSubtree(
                          key: const ValueKey<String>('player-top-hud'),
                          child: top(compact: compact),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey<String>('player-top-empty'),
                        ),
                ),
              ),
              if (p.failed)
                Positioned.fill(top: compact ? 48 : 60, child: failure())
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
                Positioned(
                  left: compact ? 10 : 18,
                  right: compact ? 10 : 18,
                  bottom: compact ? 4 : 6,
                  child: AnimatedSwitcher(
                    duration: hudDuration,
                    reverseDuration: GemiNekoMotion.resolve(
                      context,
                      const Duration(milliseconds: 90),
                    ),
                    switchInCurve: GemiNekoMotion.smoothOut,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder:
                        (Widget child, Animation<double> animation) =>
                            FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.22),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            ),
                    child: hud
                        ? KeyedSubtree(
                            key: const ValueKey<String>('player-bottom-hud'),
                            child: bottom(compact: compact),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey<String>('player-bottom-empty'),
                          ),
                  ),
                ),
                if (widget.skip > 0 && !p.locked)
                  AnimatedPositioned(
                    duration: hudDuration,
                    curve: GemiNekoMotion.smoothOut,
                    left: 12,
                    bottom: hud ? (compact ? 94 : 116) : 12,
                    child: ValueListenableBuilder(
                      valueListenable: p.clock,
                      builder: (_, time, _) {
                        final end = Duration(seconds: widget.skip);
                        if (time.position >= end) {
                          return const SizedBox.shrink();
                        }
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
                      duration: hudDuration,
                      switchInCurve: GemiNekoMotion.springOvershoot,
                      switchOutCurve: GemiNekoMotion.smoothOut,
                      child: p.rate == 2
                          ? AnimatedScale(
                              key: const ValueKey<String>('turbo-2x'),
                              scale: 1,
                              duration: hudDuration,
                              curve: GemiNekoMotion.springOvershoot,
                              child: capsule(
                                '2.0x 涡轮倍速',
                                icon: Icons.bolt_rounded,
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey<String>('turbo-idle'),
                            ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Center(
                    child: ValueListenableBuilder<_GestureFeedback?>(
                      valueListenable: _gestureFeedback,
                      builder: (_, _GestureFeedback? feedback, _) {
                        if (feedback == null) return const SizedBox.shrink();
                        return capsule(
                          feedback.label,
                          icon: feedback.icon,
                          progress: feedback.progress,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget top({required bool compact}) {
    final VisualDensity density = compact
        ? VisualDensity.compact
        : VisualDensity.standard;
    return GlassPanel(
      forceDark: true,
      radius: compact ? 18 : 24,
      child: Row(
        children: [
          IconButton(
            visualDensity: density,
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
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 13 : 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (!p.failed) ...[
            IconButton(
              visualDensity: density,
              tooltip: widget.config.enabled ? '关闭弹幕' : '弹幕',
              onPressed: p.toggleDanmaku,
              icon: Icon(
                widget.config.enabled ? Icons.subtitles : Icons.subtitles_off,
                color: Colors.white,
              ),
            ),
            IconButton(
              visualDensity: density,
              tooltip: '弹幕设置',
              onPressed: p.editDanmaku,
              icon: const Icon(Icons.tune, color: Colors.white),
            ),
          ],
          if (!p.failed)
            IconButton(
              visualDensity: density,
              tooltip: '锁屏',
              onPressed: p.toggleLock,
              icon: const Icon(Icons.lock_open, color: Colors.white),
            ),
          IconButton(
            visualDensity: density,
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
  }

  Widget bottom({required bool compact}) {
    final VisualDensity density = compact
        ? VisualDensity.compact
        : VisualDensity.standard;
    return GlassPanel(
      forceDark: true,
      radius: compact ? 18 : 24,
      child: ValueListenableBuilder<Duration?>(
        valueListenable: _seekPreview,
        builder: (_, Duration? preview, _) => ValueListenableBuilder(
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
                    compact: compact,
                    value: duration.inMilliseconds == 0
                        ? 0
                        : pos.inMilliseconds / duration.inMilliseconds,
                    duration: duration,
                    isPlaying: _activelyPlaying && visible && !p.locked,
                    onChanged: (v) => _seekPreview.value = duration * v,
                    onChangeEnd: (v) {
                      _seekPreview.value = duration * v;
                      finishGesture();
                    },
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      visualDensity: density,
                      tooltip: p.playing ? '暂停' : '播放',
                      onPressed: () => p.play(!p.playing),
                      icon: Icon(
                        p.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: compact ? 26 : 30,
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${playbackTime(pos)} / ${playbackTime(duration)}',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: compact ? 12 : 13,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: Size(40, compact ? 34 : 40),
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
                      visualDensity: density,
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
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: Size(42, compact ? 34 : 40),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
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
      ),
    );
  }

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
