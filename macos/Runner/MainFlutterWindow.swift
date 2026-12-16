import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var windowChannel: FlutterMethodChannel?
  private var fullScreenObservers: [NSObjectProtocol] = []

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // 原生无边框透明通顶标题栏：让侧栏与内容画布延伸至窗口顶边，与主题融为一体。
    self.title = "GemiNeko"
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.isMovableByWindowBackground = false
    self.minSize = NSSize(width: 680, height: 500)
    if #available(macOS 11.0, *) {
      self.toolbarStyle = .unified
    }

    let channel = FlutterMethodChannel(
      name: "com.gemineko/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    self.windowChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "startDragging":
        if let event = NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "toggleZoom":
        self.performZoom(nil)
        result(nil)
      case "isFullScreen":
        result(self.styleMask.contains(.fullScreen))
      case "setFullScreen":
        if let target = call.arguments as? Bool {
          let currentlyFullScreen = self.styleMask.contains(.fullScreen)
          if target != currentlyFullScreen {
            self.toggleFullScreen(nil)
          }
        }
        result(nil)
      case "setTheme":
        if let args = call.arguments as? [String: Any] {
          if let isDark = args["isDark"] as? Bool {
            self.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
          }
          if let argb = args["backgroundColor"] as? Int {
            let r = CGFloat((argb >> 16) & 0xFF) / 255.0
            let g = CGFloat((argb >> 8) & 0xFF) / 255.0
            let b = CGFloat(argb & 0xFF) / 255.0
            self.backgroundColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
          }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let center = NotificationCenter.default
    fullScreenObservers = [
      center.addObserver(
        forName: NSWindow.willEnterFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.windowChannel?.invokeMethod("onFullScreenChanged", arguments: true)
      },
      center.addObserver(
        forName: NSWindow.didEnterFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.windowChannel?.invokeMethod("onFullScreenChanged", arguments: true)
      },
      center.addObserver(
        forName: NSWindow.willExitFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.windowChannel?.invokeMethod("onFullScreenChanged", arguments: false)
      },
      center.addObserver(
        forName: NSWindow.didExitFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.windowChannel?.invokeMethod("onFullScreenChanged", arguments: false)
      },
    ]

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  deinit {
    let center = NotificationCenter.default
    for observer in fullScreenObservers {
      center.removeObserver(observer)
    }
  }
}
