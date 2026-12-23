// Notifications on iOS and macOS. Both Xcode projects compile this file.
#if os(iOS)
  import Flutter
  import UIKit
#else
  import Cocoa
  import FlutterMacOS
#endif
import Security
import UserNotifications

/// Talks to lib/push/push.dart. Answers a permission prompt or a message from
/// its notification without Flutter: the app may have been started for that alone.
final class Push: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Push()

  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  /// Dart is listening. What came before waits in [token] and [tap].
  private var started = false
  private var token: String?
  private var tap: [String: Any]?
  private var showing: String?

  /// Before the launch ends, or the tap that started the app is lost.
  func launch() {
    center.delegate = self
    // Yes runs a command: not from a locked device.
    let yes = UNNotificationAction(identifier: "yes", title: "Yes", options: [.authenticationRequired])
    let no = UNNotificationAction(identifier: "no", title: "No", options: [.destructive])
    let reply = UNTextInputNotificationAction(
      identifier: "reply", title: "Reply", options: [.authenticationRequired],
      textInputButtonTitle: "Send", textInputPlaceholder: "Message")
    center.setNotificationCategories([
      UNNotificationCategory(identifier: "prompt", actions: [yes, no], intentIdentifiers: []),
      UNNotificationCategory(identifier: "message", actions: [reply], intentIdentifiers: []),
    ])
  }

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dispatch/push", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "start":
        let args = call.arguments as? [String: String] ?? [:]
        Self.save(url: args["url"] ?? "", token: args["token"] ?? "")
        self.start(result)
      case "showing":
        self.showing = call.arguments as? String
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func start(_ result: @escaping FlutterResult) {
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
      DispatchQueue.main.async {
        self.started = true
        if granted {
          #if os(iOS)
            UIApplication.shared.registerForRemoteNotifications()
          #else
            NSApplication.shared.registerForRemoteNotifications()
          #endif
        }
        result(granted)
        if let token = self.token { self.channel?.invokeMethod("token", arguments: token) }
        if let tap = self.tap {
          self.tap = nil
          self.channel?.invokeMethod("tapped", arguments: tap)
        }
      }
    }
  }

  func registered(_ data: Data) {
    let token = data.map { String(format: "%02x", $0) }.joined()
    self.token = token
    if started { channel?.invokeMethod("token", arguments: token) }
  }

  func failed(_ error: Error) {
    NSLog("No push token: %@", error.localizedDescription)
  }

  /// The app is in front: it shows all there is to know.
  func active() {
    center.removeAllDeliveredNotifications()
  }

  /// A push without anything to show: a chat was read on another device.
  func silent(_ info: [AnyHashable: Any], done: @escaping () -> Void) {
    guard info["kind"] as? String == "clear", let session = info["session"] as? String else { return done() }
    center.getDeliveredNotifications { all in
      let read = all.filter { $0.request.content.userInfo["session"] as? String == session }
      self.center.removeDeliveredNotifications(withIdentifiers: read.map(\.request.identifier))
      DispatchQueue.main.async(execute: done)
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let session = notification.request.content.userInfo["session"] as? String
    DispatchQueue.main.async {
      let reading = session != nil && session == self.showing
      done(reading ? [] : [.banner, .list, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let session = info["session"] as? String ?? ""
    switch response.actionIdentifier {
    case "yes", "no":
      answer(
        ["session": session, "id": info["id"] as? String ?? "", "answer": response.actionIdentifier],
        failed: "Not answered", why: "The server could not be reached. Open the chat to answer.", done: done)
    case "reply":
      let text = (response as? UNTextInputNotificationResponse)?.userText
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if text.isEmpty { return done() }
      answer(["session": session, "text": text], failed: "Your reply may not have been sent", why: text, done: done)
    case UNNotificationDefaultActionIdentifier:
      let tap = ["kind": info["kind"] as? String ?? "", "session": session]
      DispatchQueue.main.async {
        if self.started { self.channel?.invokeMethod("tapped", arguments: tap) } else { self.tap = tap }
        done()
      }
    default:
      done()
    }
  }

  private func answer(_ what: [String: String], failed: String, why: String, done: @escaping () -> Void) {
    func finish(_ ok: Bool) {
      if !ok {
        let note = UNMutableNotificationContent()
        note.title = failed
        note.body = why
        note.userInfo = ["kind": "message", "session": what["session"] ?? ""]
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: note, trigger: nil))
      }
      DispatchQueue.main.async(execute: done)
    }
    guard let (base, token) = Self.load(), let url = URL(string: base + "/v1/answer"),
      let body = try? JSONSerialization.data(withJSONObject: what)
    else { return finish(false) }
    var request = URLRequest(url: url, timeoutInterval: 25)
    request.httpMethod = "POST"
    request.httpBody = body
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    URLSession.shared.dataTask(with: request) { _, response, _ in
      // 409: that prompt is no longer open. The chat says so.
      let status = (response as? HTTPURLResponse)?.statusCode
      finish(status == 200 || status == 409)
    }.resume()
  }

  // The server's address and token, in the keychain.
  private static let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword, kSecAttrService: "dispatch.push", kSecAttrAccount: "server",
  ]

  private static func save(url: String, token: String) {
    guard load().map({ $0 != (url, token) }) ?? true else { return }
    SecItemDelete(item as CFDictionary)
    var new = item
    new[kSecValueData] = Data((url + "\n" + token).utf8)
    new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(new as CFDictionary, nil)
  }

  private static func load() -> (String, String)? {
    var query = item
    query[kSecReturnData] = true
    var found: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data
    else { return nil }
    let parts = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    return parts.count == 2 ? (parts[0], parts[1]) : nil
  }
}
