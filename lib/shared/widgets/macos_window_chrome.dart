/// macOS 原生通顶透明标题栏桥接、红绿灯安全区避让与主题外观同步（零第三方窗口插件依赖）。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 侧栏顶部供 macOS 红绿灯按钮停靠与拖拽的通顶高度（单位：逻辑像素）。
const double kMacOsSidebarTopInset = 36;

/// 无侧栏页面（窄屏主壳、详情页等）左上角避让红绿灯的水平安全区宽度。
const double kMacOsTrafficLightsLeftInset = 78;

/// 沉浸全屏浮层（播放器 / 漫画阅读器）顶部 HUD 避让红绿灯的垂直偏移。
const double kMacOsOverlayHudTopInset = 28;

/// 当前运行时是否启用 macOS 原生透明通顶标题栏适配（真实 macOS 应用启动时置为 `true`，测试可按需覆写）。
final Provider<bool> macOsDesktopChromeProvider = Provider<bool>((_) => false);

class MacOsFullScreenController extends Notifier<bool> {
  @override
  bool build() => false;

  void setFullScreen(bool value) {
    if (state != value) state = value;
  }
}

/// 当前 macOS 窗口是否处于系统全屏态（全屏时红绿灯自动收起，无需保留避让空间）。
final NotifierProvider<MacOsFullScreenController, bool>
macOsWindowFullScreenProvider =
    NotifierProvider<MacOsFullScreenController, bool>(
      MacOsFullScreenController.new,
    );

/// 当前窗口左上角是否需要为 macOS 原生红绿灯按钮留白。
bool hasMacOsTrafficLights(WidgetRef ref) =>
    ref.watch(macOsDesktopChromeProvider) &&
    !ref.watch(macOsWindowFullScreenProvider);

abstract final class MacOsWindowBridge {
  static const MethodChannel _channel = MethodChannel('com.gemineko/window');

  static Future<void> startDragging() async {
    try {
      await _channel.invokeMethod<void>('startDragging');
    } on MissingPluginException {
      // 单元测试或非 macOS 平台安全忽略。
    } on PlatformException {
      // 忽略偶发系统事件失效。
    }
  }

  static Future<void> toggleZoom() async {
    try {
      await _channel.invokeMethod<void>('toggleZoom');
    } on MissingPluginException {
      // 忽略。
    } on PlatformException {
      // 忽略。
    }
  }

  static Future<void> syncTheme({
    required bool isDark,
    required Color backgroundColor,
  }) async {
    try {
      await _channel.invokeMethod<void>('setTheme', <String, Object>{
        'isDark': isDark,
        'backgroundColor': backgroundColor.toARGB32(),
      });
    } on MissingPluginException {
      // 忽略。
    } on PlatformException {
      // 忽略。
    }
  }

  static Future<bool> queryFullScreen() async {
    try {
      return await _channel.invokeMethod<bool>('isFullScreen') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> setFullScreen(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setFullScreen', enabled);
    } on MissingPluginException {
      // 单元测试或非 macOS 平台安全忽略。
    } on PlatformException {
      // 忽略偶发系统全屏切换拒绝。
    }
  }

  static void attachFullScreenHandler(ValueChanged<bool> onChanged) {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onFullScreenChanged' && call.arguments is bool) {
        onChanged(call.arguments as bool);
      }
    });
  }

  static void detachFullScreenHandler() {
    _channel.setMethodCallHandler(null);
  }
}

/// macOS 窗口顶部可拖拽空白区域：按住空白处拖动窗口，双击缩放，不阻塞内部按钮与 Tab 点击。
class MacOsWindowDragRegion extends ConsumerWidget {
  const MacOsWindowDragRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(macOsDesktopChromeProvider)) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => unawaited(MacOsWindowBridge.startDragging()),
      onDoubleTap: () => unawaited(MacOsWindowBridge.toggleZoom()),
      child: child,
    );
  }
}

/// 顶层同步组件：跟随亮/暗/OLED 主题同步原生 macOS 窗口外观与底色，并订阅全屏状态变化。
class MacOsWindowChromeSync extends ConsumerStatefulWidget {
  const MacOsWindowChromeSync({
    super.key,
    required this.isDark,
    required this.backgroundColor,
    required this.child,
  });

  final bool isDark;
  final Color backgroundColor;
  final Widget child;

  @override
  ConsumerState<MacOsWindowChromeSync> createState() =>
      _MacOsWindowChromeSyncState();
}

class _MacOsWindowChromeSyncState extends ConsumerState<MacOsWindowChromeSync> {
  bool? _syncedDark;
  Color? _syncedColor;
  bool _handlerAttached = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(macOsDesktopChromeProvider)) return;
      _handlerAttached = true;
      MacOsWindowBridge.attachFullScreenHandler((bool fullScreen) {
        if (!mounted) return;
        ref
            .read(macOsWindowFullScreenProvider.notifier)
            .setFullScreen(fullScreen);
      });
      unawaited(
        MacOsWindowBridge.queryFullScreen().then((bool fullScreen) {
          if (!mounted) return;
          ref
              .read(macOsWindowFullScreenProvider.notifier)
              .setFullScreen(fullScreen);
        }),
      );
      _syncIfNeeded();
    });
  }

  @override
  void didUpdateWidget(covariant MacOsWindowChromeSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ref.read(macOsDesktopChromeProvider)) {
      _syncIfNeeded();
    }
  }

  @override
  void dispose() {
    if (_handlerAttached) {
      MacOsWindowBridge.detachFullScreenHandler();
    }
    super.dispose();
  }

  void _syncIfNeeded() {
    if (_syncedDark == widget.isDark &&
        _syncedColor == widget.backgroundColor) {
      return;
    }
    _syncedDark = widget.isDark;
    _syncedColor = widget.backgroundColor;
    unawaited(
      MacOsWindowBridge.syncTheme(
        isDark: widget.isDark,
        backgroundColor: widget.backgroundColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
