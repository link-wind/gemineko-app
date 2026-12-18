part of 'player_page.dart';

class _GestureFeedback {
  const _GestureFeedback({
    required this.icon,
    required this.label,
    this.progress,
    this.forward,
  });

  final IconData icon;
  final String label;
  final double? progress;
  final bool? forward;
}

class _PlayerStage extends StatefulWidget {
  const _PlayerStage({
    super.key,
    required this.page,
    required this.config,
    required this.skip,
    required this.wide,
    required this.theater,
    required this.overlayPanel,
  });
  final _PlayerPageState page;
  final int skip;
  final DanmakuConfig config;
  final bool wide;
  final bool theater;
  final bool overlayPanel;
  @override
  State<_PlayerStage> createState() => _PlayerStageState();
}

class _PlayerStageState extends State<_PlayerStage> {
  _PlayerPageState get p => widget.page;
  Timer? hide;
  Timer? _flashTimer, _streakTimer;
  int _seconds = 0;
  int? _episode;

  static const Duration _autoHideDelay = Duration(milliseconds: 5000);
  static const Duration _tapAutoWakeGuard = Duration(milliseconds: 500);

  DateTime? _lastAutoWakeAt;

  void confirmPlayback() {
    if (!wasPlaying && _activelyPlaying) {
      wasPlaying = true;
      _lastPlayingState = p.playing;
      if (!visible) _lastAutoWakeAt = DateTime.now();
      setState(() => visible = true);
      scheduleHide();
    }
  }

  void wake() {
    if (!visible) {
      _lastAutoWakeAt = DateTime.now();
      setState(() => visible = true);
    }
    scheduleHide();
  }

  void _skip(bool forward) {
    final int step = forward ? 10 : -10;
    final Duration before = p.position;
    final Duration target = p.bound(before + Duration(seconds: step));
    final int actual = (target - before).inSeconds;
    p.seek(target);
    if (actual != 0) {
      _seconds = _seconds.sign == actual.sign ? _seconds + actual : actual;
    } else if (_seconds == 0) {
      _seconds = step;
    }
    _streakTimer?.cancel();
    _streakTimer = Timer(
      const Duration(milliseconds: 1200),
      () => _seconds = 0,
    );
    _flashGesture(
      _GestureFeedback(
        icon: forward ? FLucideIcons.fastForward : FLucideIcons.rewind,
        label: actual == 0
            ? (forward ? '已到片尾' : '已到片头')
            : '${forward ? "快进" : "快退"} ${_seconds.abs()}s',
        forward: forward,
      ),
    );
  }

  bool visible = true, right = false;
  late Duration origin;
  double delta = 0;
  (int generation, int episode)? _dragContext;
  (int generation, int episode)? _barDragContext;
  bool wasPlaying = false;
  bool _lastPlayingState = false;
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
  void initState() {
    super.initState();
    generation = p.generation;
    _episode = p.episode;
    _lastPlayingState = p.playing;
    wasPlaying = _activelyPlaying;
    scheduleHide();
  }

  @override
  void didUpdateWidget(_PlayerStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = generation != p.generation || _episode != p.episode;
    if (changed) {
      _episode = p.episode;
      _seconds = 0;
      _dragContext = null;
      _barDragContext = null;
      generation = p.generation;
    }
    final bool playingToggled = p.playing != _lastPlayingState;
    if (changed || playingToggled) {
      _lastPlayingState = p.playing;
      wasPlaying = _activelyPlaying;
      if (!visible) _lastAutoWakeAt = DateTime.now();
      visible = true;
      _seekPreview.value = null;
      if (changed || _gestureFeedback.value?.forward == null) {
        _gestureFeedback.value = null;
      }
      scheduleHide();
    } else if (_activelyPlaying != wasPlaying) {
      // 仅缓冲状态瞬态抖动时不强行改写显隐状态，只刷新自动隐藏倒计时，避免与用户点击呼出竞态。
      wasPlaying = _activelyPlaying;
      scheduleHide();
    }
  }

  void scheduleHide() {
    hide?.cancel();
    if (visible &&
        !p.drawerOpen &&
        _activelyPlaying &&
        _seekPreview.value == null &&
        !p.holding) {
      hide = Timer(_autoHideDelay, () {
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
    _streakTimer?.cancel();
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

  Widget capsule(String label, {IconData? icon, double? progress}) {
    final bool isOled = context.gemiColors.isOled;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isOled ? const Color(0xFF000000) : const Color(0xBD09090B),
        borderRadius: BorderRadius.circular(progress == null ? 999 : 12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.6,
        ),
      ),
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
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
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
  }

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

    final stage = Listener(
      onPointerDown: (_) => hide?.cancel(),
      onPointerUp: (_) => scheduleHide(),
      onPointerCancel: (_) => scheduleHide(),
      child: LayoutBuilder(
        builder: (context, box) {
          final bool compact = box.maxHeight < 340 || box.maxWidth < 380;
          final EdgeInsets safePad = p.fullscreen
              ? MediaQuery.paddingOf(context)
              : EdgeInsets.zero;
          final bool showMacOsLights = hasMacOsTrafficLights(p.ref);
          final double topHudOffset =
              (compact ? 4 : 6) +
              (showMacOsLights ? kMacOsOverlayHudTopInset : safePad.top);
          final double leftHudInset = (compact ? 6 : 8) + safePad.left;
          final double rightHudInset = (compact ? 8 : 12) + safePad.right;
          final double bottomLeftInset = (compact ? 8 : 18) + safePad.left;
          final double bottomRightInset = (compact ? 8 : 18) + safePad.right;
          final double bottomHudOffset = (compact ? 4 : 6) + safePad.bottom;
          return Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const Key('player-screen'),
                behavior: HitTestBehavior.opaque,
                onTap: !interactive
                    ? null
                    : () {
                        final DateTime? autoWake = _lastAutoWakeAt;
                        if (visible &&
                            autoWake != null &&
                            DateTime.now().difference(autoWake) <
                                _tapAutoWakeGuard) {
                          // 刚由自动唤醒显示控制栏时，紧随其后的单击只续期而不立刻反向收起。
                          _lastAutoWakeAt = null;
                          scheduleHide();
                          return;
                        }
                        _lastAutoWakeAt = null;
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
                          _skip(false);
                        } else if (dx != null && dx > box.maxWidth * 0.70) {
                          _skip(true);
                        } else {
                          _seconds = 0;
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
                        _dragContext = (p.generation, p.episode);
                        origin = p.position;
                        delta = 0;
                      },
                onHorizontalDragUpdate: !interactive
                    ? null
                    : (details) {
                        if (_dragContext != (p.generation, p.episode)) return;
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
                              ? FLucideIcons.fastForward
                              : FLucideIcons.rewind,
                          label:
                              '${delta >= 0 ? "快进" : "快退"}  ${playbackTime(next)}',
                          progress: totalMs > 0
                              ? next.inMilliseconds / totalMs
                              : null,
                        );
                      },
                onHorizontalDragEnd: !interactive
                    ? null
                    : (_) {
                        final bool valid =
                            _dragContext == (p.generation, p.episode);
                        _dragContext = null;
                        finishGesture(commit: valid);
                      },
                onHorizontalDragCancel: !interactive
                    ? null
                    : () {
                        _dragContext = null;
                        finishGesture(commit: false);
                      },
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
                                ? FLucideIcons.volumeX
                                : FLucideIcons.volume2,
                            label: '音量 ${vol.round()}%',
                            progress: vol / 100.0,
                          );
                        } else {
                          final double nextBrightness =
                              (_brightness.value + change).clamp(0.35, 1.0);
                          _brightness.value = nextBrightness;
                          _gestureFeedback.value = _GestureFeedback(
                            icon: FLucideIcons.sun,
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
              if (!context.gemiColors.isOled)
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
                          stops: [0.0, 0.24, 0.42, 0.62, 0.80, 1.0],
                          colors: [
                            Color(0xD6000000),
                            Color(0x52000000),
                            Colors.transparent,
                            Colors.transparent,
                            Color(0x5C000000),
                            Color(0xE0000000),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (p.buffering && !p.failed)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      key: const ValueKey<String>('player-buffering-badge'),
                      width: 48,
                      height: 48,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.gemiColors.isOled
                            ? const Color(0xFF000000)
                            : const Color(0xBF09090B),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.18),
                          width: 0.6,
                        ),
                      ),
                      child: const CircularProgressIndicator(
                        strokeWidth: 2.6,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              if (showMacOsLights)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: kMacOsOverlayHudTopInset,
                  child: MacOsWindowDragRegion(child: SizedBox.expand()),
                ),
              Positioned(
                top: topHudOffset,
                left: leftHudInset,
                right: rightHudInset,
                child: ExcludeFocus(
                  excluding: !hud && !p.failed,
                  child: IgnorePointer(
                    ignoring: !hud && !p.failed,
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
                ),
              ),
              if (p.failed)
                Positioned.fill(
                  top: topHudOffset + (compact ? 44 : 54),
                  child: failure(),
                )
              else ...[
                if (p.locked)
                  Positioned(
                    right: 10 + safePad.right,
                    top:
                        12 +
                        (showMacOsLights
                            ? kMacOsOverlayHudTopInset
                            : safePad.top),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.gemiColors.isOled
                            ? const Color(0xFF000000)
                            : const Color(0xA609090B),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                          width: 0.6,
                        ),
                      ),
                      child: IconButton(
                        tooltip: '解锁',
                        onPressed: () {
                          p.toggleLock();
                          setState(() => visible = true);
                          scheduleHide();
                        },
                        icon: const Icon(
                          FLucideIcons.lock,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: bottomLeftInset,
                  right: bottomRightInset,
                  bottom: bottomHudOffset,
                  child: ExcludeFocus(
                    excluding: !hud,
                    child: IgnorePointer(
                      ignoring: !hud,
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
                                key: const ValueKey<String>(
                                  'player-bottom-hud',
                                ),
                                child: bottom(compact: compact),
                              )
                            : const SizedBox.shrink(
                                key: ValueKey<String>('player-bottom-empty'),
                              ),
                      ),
                    ),
                  ),
                ),
                if (widget.skip > 0 && !p.locked)
                  AnimatedPositioned(
                    duration: hudDuration,
                    curve: GemiNekoMotion.smoothOut,
                    left: 12 + safePad.left,
                    bottom: hud
                        ? (compact ? 94 : 116) + safePad.bottom
                        : 12 + safePad.bottom,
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
                                icon: FLucideIcons.zap,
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
                        if (feedback.forward != null) {
                          return _SeekRipple(
                            key: ObjectKey(feedback),
                            feedback: feedback,
                          );
                        }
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
    return MouseRegion(
      cursor: !hud && _activelyPlaying && interactive && !p.drawerOpen
          ? SystemMouseCursors.none
          : MouseCursor.defer,
      onHover: (PointerHoverEvent event) {
        // 仅响应桌面鼠标/触控板悬停，屏蔽移动端触摸事件误触发 hover 导致点击呼出后立即反关。
        if (event.kind != PointerDeviceKind.mouse &&
            event.kind != PointerDeviceKind.trackpad) {
          return;
        }
        if (interactive &&
            !p.drawerOpen &&
            ModalRoute.of(context)?.isCurrent != false) {
          wake();
        }
      },
      child: stage,
    );
  }

  Widget top({required bool compact}) {
    final VisualDensity density = compact
        ? VisualDensity.compact
        : VisualDensity.standard;
    final bool isOled = context.gemiColors.isOled;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isOled ? const Color(0xFF000000) : Colors.transparent,
        borderRadius: isOled ? BorderRadius.circular(10) : BorderRadius.zero,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 2 : 4,
          vertical: compact ? 1 : 2,
        ),
        child: Row(
          children: [
            IconButton(
              visualDensity: density,
              tooltip: '返回',
              onPressed: p.exit,
              icon: const Icon(
                FLucideIcons.arrowLeft,
                size: 19,
                color: Colors.white,
              ),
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
                  shadows: isOled
                      ? null
                      : const <Shadow>[
                          Shadow(
                            color: Color(0xA6000000),
                            blurRadius: 8,
                            offset: Offset(0, 1),
                          ),
                        ],
                ),
              ),
            ),
            if (widget.overlayPanel && !p.locked)
              IconButton(
                visualDensity: density,
                tooltip: '选集与换源',
                onPressed: () {
                  if (!p.locked && widget.overlayPanel) {
                    Scaffold.of(context).openEndDrawer();
                  }
                },
                icon: const Icon(
                  FLucideIcons.listVideo,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            if (!p.failed) ...[
              IconButton(
                visualDensity: density,
                tooltip: widget.config.enabled ? '关闭弹幕' : '弹幕',
                onPressed: p.toggleDanmaku,
                icon: Icon(
                  widget.config.enabled
                      ? FLucideIcons.captions
                      : FLucideIcons.captionsOff,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              IconButton(
                visualDensity: density,
                tooltip: '弹幕设置',
                onPressed: p.editDanmaku,
                icon: const Icon(
                  FLucideIcons.slidersHorizontal,
                  size: 17,
                  color: Colors.white,
                ),
              ),
            ],
            if (!p.failed)
              IconButton(
                visualDensity: density,
                tooltip: '锁屏',
                onPressed: p.toggleLock,
                icon: const Icon(
                  FLucideIcons.lockOpen,
                  size: 17,
                  color: Colors.white,
                ),
              ),
            if (p.failed && widget.wide && widget.theater && !p.fullscreen)
              IconButton(
                visualDensity: density,
                tooltip: '退出剧场模式',
                onPressed: p.toggleTheater,
                icon: const Icon(
                  FLucideIcons.panelRightOpen,
                  size: 17,
                  color: Colors.white,
                ),
              ),
            if (p.failed && p.fullscreen)
              IconButton(
                visualDensity: density,
                tooltip: '退出全屏',
                onPressed: p.toggleFullscreen,
                icon: const Icon(
                  FLucideIcons.minimize2,
                  size: 17,
                  color: Colors.white,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget bottom({required bool compact}) {
    final VisualDensity density = compact
        ? VisualDensity.compact
        : VisualDensity.standard;
    final bool isOled = context.gemiColors.isOled;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isOled ? const Color(0xFF000000) : Colors.transparent,
        borderRadius: isOled ? BorderRadius.circular(10) : BorderRadius.zero,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 2 : 4,
          vertical: compact ? 1 : 2,
        ),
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
                  child: PlaybackProgressBar(
                    compact: compact,
                    value: duration.inMilliseconds == 0
                        ? 0
                        : pos.inMilliseconds / duration.inMilliseconds,
                    duration: duration,
                    isPlaying: _activelyPlaying && visible && !p.locked,
                    onChanged: (v) {
                      _barDragContext ??= (p.generation, p.episode);
                      if (_barDragContext != (p.generation, p.episode)) return;
                      _seekPreview.value = duration * v;
                    },
                    onChangeEnd: (v) {
                      final bool valid =
                          _barDragContext == null ||
                          _barDragContext == (p.generation, p.episode);
                      _barDragContext = null;
                      if (valid) _seekPreview.value = duration * v;
                      finishGesture(commit: valid);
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
                        p.playing ? FLucideIcons.pause : FLucideIcons.play,
                        color: Colors.white,
                        size: compact ? 20 : 22,
                      ),
                    ),
                    if (p.hasNext)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '下一集',
                        onPressed: p.nextEpisode,
                        icon: const Icon(
                          FLucideIcons.skipForward,
                          size: 18,
                          color: Colors.white,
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
                        minimumSize: Size(compact ? 36 : 40, compact ? 34 : 40),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 4 : 6,
                        ),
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
                            ? const TextStyle(color: Color(0xFFFFE082))
                            : null,
                      ),
                    ),
                    IconButton(
                      visualDensity: density,
                      tooltip: p.volume == 0 ? '取消静音' : '静音',
                      onPressed: p.mute,
                      icon: Icon(
                        p.volume == 0
                            ? FLucideIcons.volumeX
                            : FLucideIcons.volume2,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    if (widget.wide)
                      SizedBox(
                        width: 92,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white.withValues(
                              alpha: 0.24,
                            ),
                            thumbColor: Colors.white,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 11,
                            ),
                          ),
                          child: Slider(
                            value: p.volume,
                            max: 100,
                            onChanged: p.setVolume,
                          ),
                        ),
                      ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: Size(compact ? 38 : 42, compact ? 34 : 40),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 4 : 6,
                        ),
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
                    if (widget.wide && !p.fullscreen)
                      IconButton(
                        visualDensity: density,
                        tooltip: widget.theater ? '退出剧场模式' : '剧场模式',
                        onPressed: p.toggleTheater,
                        icon: Icon(
                          widget.theater
                              ? FLucideIcons.panelRightOpen
                              : FLucideIcons.panelRightClose,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    IconButton(
                      visualDensity: density,
                      tooltip: p.fullscreen ? '退出全屏' : '全屏',
                      onPressed: p.toggleFullscreen,
                      icon: Icon(
                        p.fullscreen
                            ? FLucideIcons.minimize2
                            : FLucideIcons.maximize2,
                        size: 17,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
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

class _SeekRipple extends StatelessWidget {
  const _SeekRipple({super.key, required this.feedback});
  final _GestureFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final forward = feedback.forward!;
    final reduced = GemiNekoMotion.reduced(context);
    final bool isOled = context.gemiColors.isOled;
    final Widget badge = DecoratedBox(
      key: const ValueKey<String>('player-seek-badge'),
      decoration: BoxDecoration(
        color: isOled ? const Color(0xFF000000) : const Color(0xB809090B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
          width: 0.6,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(feedback.icon, size: 28, color: Colors.white),
            const SizedBox(height: 4),
            Text(
              feedback.label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return Align(
      alignment: forward ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .5,
        heightFactor: 1,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 850),
          builder: (_, t, child) => Opacity(
            opacity: reduced ? 1 : ((1 - t) * 4).clamp(0, 1),
            child: isOled
                ? Center(child: child)
                : CustomPaint(
                    painter: _ArcLight(
                      forward,
                      reduced ? 1 : Curves.easeOut.transform(t),
                    ),
                    child: Center(child: child),
                  ),
          ),
          child: badge,
        ),
      ),
    );
  }
}

class _ArcLight extends CustomPainter {
  const _ArcLight(this.forward, this.progress);
  final bool forward;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(forward ? size.width : 0, size.height / 2);
    final radius = size.width * (.68 + .32 * progress);
    canvas.clipRect(Offset.zero & size);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Colors.black45,
            Colors.black26,
            Colors.white24,
            Colors.transparent,
          ],
          stops: [0, .76, .95, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(_ArcLight old) =>
      progress != old.progress || forward != old.forward;
}
