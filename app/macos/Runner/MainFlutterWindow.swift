import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    Push.shared.attach(flutterViewController.engine.binaryMessenger)
    Video.attach(flutterViewController.engine.binaryMessenger)
    Lock.attach(flutterViewController.engine.binaryMessenger)
    Cutout.attach(flutterViewController.engine.binaryMessenger)
    Sounds.attach(flutterViewController.engine.binaryMessenger)
    Share.attach(flutterViewController.engine.binaryMessenger)
    CallTest.attach(flutterViewController.engine.binaryMessenger)
    FlutterMethodChannel(name: "dispatch/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "widen":
          self?.widen(to: call.arguments as? Double ?? 0)
          result(self.map { Double($0.frame.width) })
        case "restore":
          self?.restore()
          result(nil)
        default: result(FlutterMethodNotImplemented)
        }
      }

    super.awakeFromNib()

    // Opens where it was, at the size it had. macOS moves it onto a screen when
    // the one it was on is gone.
    let name = "main"
    self.setFrameUsingName(name)
    self.setFrameAutosaveName(name)
  }

  /// What it was before the app made it wider, and what it became.
  private var widened: (from: NSRect, to: NSRect)?

  /// To the right as far as the screen goes, then to the left.
  private func widen(to width: CGFloat) {
    guard !styleMask.contains(.fullScreen), let room = screen?.visibleFrame, frame.width < width else { return }
    let before = frame
    var after = before
    after.size.width = max(before.width, min(width, room.width))
    after.origin.x = max(min(before.minX, room.maxX - after.width), min(before.minX, room.minX))
    guard after.width > before.width else { return }
    setFrame(after, display: true, animate: true)
    widened = (before, frame)
  }

  /// Back, unless it was resized since. It can have been moved.
  private func restore() {
    defer { widened = nil }
    guard let (from, to) = widened, !styleMask.contains(.fullScreen), frame.size == to.size else { return }
    var back = frame
    back.origin.x += from.minX - to.minX
    back.size.width = from.width
    setFrame(back, display: true, animate: true)
  }
}
