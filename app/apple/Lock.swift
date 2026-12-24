// Asks for the device's own lock: face, finger, code. Both Xcode projects
// compile this file.
import LocalAuthentication

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Talks to lib/ui/app_lock.dart.
enum Lock {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/lock", binaryMessenger: messenger).setMethodCallHandler { call, result in
      let context = LAContext()
      let able = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
      switch call.method {
      case "able":
        result(able)
      case "ask":
        // Without a lock there is nothing to ask for.
        guard able else { return result(true) }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "open your chats") { yes, _ in
          DispatchQueue.main.async { result(yes) }
        }
      case "hide":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
