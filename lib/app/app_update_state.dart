part of 'app_state.dart';

enum AppUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  readyToInstall,
  error,
}

class AppUpdateState {
  const AppUpdateState(
    this.phase, {
    this.release,
    this.received = 0,
    this.total,
    this.message,
    this.showBanner = false,
    this.opening = false,
  });

  final AppUpdatePhase phase;
  final AppRelease? release;
  final int received;
  final int? total;
  final String? message;
  final bool showBanner;
  final bool opening;

  bool get busy =>
      opening ||
      phase == AppUpdatePhase.checking ||
      phase == AppUpdatePhase.downloading ||
      phase == AppUpdatePhase.verifying;
}

final appUpdateInstallerProvider = Provider((_) => AppUpdateInstaller());
final startupUpdateCheckProvider = Provider(
  (_) => !Platform.environment.containsKey('FLUTTER_TEST'),
);
final appUpdateProvider = NotifierProvider<AppUpdateController, AppUpdateState>(
  AppUpdateController.new,
);

class AppUpdateController extends Notifier<AppUpdateState> {
  CancelToken? _token;
  VerifiedInstaller? _ready;

  @override
  AppUpdateState build() {
    ref.watch(playerPrefsProvider.select((p) => p.updateMirrorBaseUrl));
    ref.onDispose(() {
      _token?.cancel();
      _ready = null;
    });
    return const AppUpdateState(AppUpdatePhase.idle);
  }

  AppUpdater _client() => AppUpdater(
    ref.read(metadataDioProvider),
    mirrorBaseUrl: ref.read(playerPrefsProvider).updateMirrorBaseUrl,
  );

  Future<void> check({bool silent = false}) async {
    if (state.busy || (silent && state.phase != AppUpdatePhase.idle)) return;
    final prefs = ref.read(playerPrefsProvider);
    if (silent) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!shouldCheckUpdates(
        enabled: prefs.autoCheckUpdates,
        lastMs: prefs.lastUpdateCheckMs,
        nowMs: now,
      )) {
        return;
      }
      ref.read(playerPrefsProvider.notifier).recordUpdateCheck(now);
    }
    final token = _token = CancelToken();
    state = const AppUpdateState(AppUpdatePhase.checking);
    _ready = null;
    try {
      final installer = ref.read(appUpdateInstallerProvider);
      final client = _client();
      final abis = await installer.supportedAbis();
      if (token.isCancelled) return;
      final release = await client.check(installer.platform, abis, token);
      if (token.isCancelled) return;
      final current = ref.read(playerPrefsProvider);
      if (release == null) {
        state = const AppUpdateState(AppUpdatePhase.upToDate);
      } else if (silent &&
          (!current.autoCheckUpdates ||
              !release.shouldNotify(current.ignoredUpdateTag))) {
        state = const AppUpdateState(AppUpdatePhase.idle);
      } else {
        state = AppUpdateState(
          AppUpdatePhase.available,
          release: release,
          showBanner: silent,
        );
      }
    } catch (error) {
      if (!token.isCancelled) {
        if (silent) {
          state = const AppUpdateState(AppUpdatePhase.idle);
        } else {
          _fail(error);
        }
      }
    }
  }

  void dismiss() {
    if (state.showBanner) {
      state = AppUpdateState(AppUpdatePhase.available, release: state.release);
    }
  }

  void ignore() {
    final release = state.release;
    if (state.busy || release == null) return;
    ref.read(playerPrefsProvider.notifier).ignoreUpdate(release.tag);
    _ready = null;
    state = const AppUpdateState(AppUpdatePhase.idle);
  }

  void cancel() {
    if (state.phase == AppUpdatePhase.downloading ||
        state.phase == AppUpdatePhase.verifying) {
      _token?.cancel();
    }
  }

  Future<void> install() async {
    final release = state.release;
    if (release == null || !release.canAutoInstall || state.busy) return;
    final token = _token = CancelToken();
    final installer = ref.read(appUpdateInstallerProvider);
    void verifying() {
      if (!token.isCancelled) {
        state = AppUpdateState(AppUpdatePhase.verifying, release: release);
      }
    }

    var package = _ready;
    _ready = null;
    try {
      if (package == null) {
        state = AppUpdateState(AppUpdatePhase.downloading, release: release);
        final client = _client();
        final progressClock = Stopwatch();
        package = await client.download(
          release,
          await installer.cacheDirectory(),
          token,
          onProgress: (received, total) {
            if (!token.isCancelled &&
                (received == total ||
                    !progressClock.isRunning ||
                    progressClock.elapsedMilliseconds >= 100)) {
              progressClock
                ..reset()
                ..start();
              state = AppUpdateState(
                AppUpdatePhase.downloading,
                release: release,
                received: received,
                total: total,
              );
            }
          },
          onVerifying: verifying,
        );
      } else {
        verifying();
        await package.verify(token);
      }
      if (token.isCancelled) throw const NetworkFailure('更新已取消');
      _ready = package;
      state = AppUpdateState(
        AppUpdatePhase.readyToInstall,
        release: release,
        opening: true,
        message: '已通过 SHA-256 校验，正在打开安装包…',
      );
      final message = await installer.install(package);
      if (!token.isCancelled) {
        state = AppUpdateState(
          AppUpdatePhase.readyToInstall,
          release: release,
          message: message,
        );
      }
    } catch (error) {
      if (_ready == null && package != null) {
        try {
          await package.delete();
        } on FileSystemException {
          if (ref.mounted && _token == token && state.release == release) {
            _fail(
              const FormatException('已阻止安装，清理临时文件失败，请检查存储权限'),
              release: release,
            );
          }
          return;
        }
      }
      if (!ref.mounted || _token != token || state.release != release) return;
      if (token.isCancelled) {
        state = AppUpdateState(AppUpdatePhase.available, release: release);
      } else {
        _fail(error, release: release);
      }
    }
  }

  void _fail(Object error, {AppRelease? release}) {
    final message = switch (error) {
      FormatException e => e.message,
      NetworkFailure e => e.message,
      PlatformException e => e.message ?? '请检查系统安装权限后重试',
      ProcessException _ => '无法打开安装包，请检查系统权限后重试',
      FileSystemException _ => '无法读写安装包，请检查剩余空间后重试',
      _ => '更新失败，请检查网络或系统权限后重试',
    };
    state = AppUpdateState(
      AppUpdatePhase.error,
      release: release,
      message: message,
    );
  }
}
