import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  /// Runs from the start, and not only once there is a screen: iOS also starts
  /// the app for a call on a locked phone.
  let engine = FlutterEngine(name: "dispatch")

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    engine.run()
    GeneratedPluginRegistrant.register(with: engine)
    Push.shared.attach(engine.binaryMessenger)
    Video.attach(engine.binaryMessenger)
    Lock.attach(engine.binaryMessenger)
    Cutout.attach(engine.binaryMessenger)
    Sounds.attach(engine.binaryMessenger)
    Share.attach(engine.binaryMessenger)
    // A game with a controller: nobody touches the screen (lib/ui/fast/controller.dart).
    FlutterMethodChannel(name: "dispatch/awake", binaryMessenger: engine.binaryMessenger).setMethodCallHandler { call, result in
      application.isIdleTimerDisabled = call.arguments as? Bool ?? false
      result(nil)
    }
    let ok = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    Push.shared.launch()
    NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in Push.shared.active() }
    return ok
  }

  override func application(
    _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Push.shared.registered(deviceToken)
  }

  override func application(
    _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    Push.shared.failed(error)
  }

  override func application(
    _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    Push.shared.silent(userInfo) { completionHandler(.noData) }
  }
}
