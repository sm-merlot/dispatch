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
    CallTest.attach(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()

    // Opens where it was, at the size it had. macOS moves it onto a screen when
    // the one it was on is gone.
    let name = "main"
    self.setFrameUsingName(name)
    self.setFrameAutosaveName(name)
  }
}
