import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    Push.shared.launch()
  }

  override func applicationDidBecomeActive(_ notification: Notification) {
    Push.shared.active()
  }

  override func application(
    _ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Push.shared.registered(deviceToken)
  }

  override func application(
    _ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    Push.shared.failed(error)
  }

  override func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
    Push.shared.silent(userInfo) {}
  }

  /// From the share extension, or the page of an invitation. The app may have been in front already.
  override func application(_ application: NSApplication, open urls: [URL]) {
    Share.look()
    Links.opened(urls)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
