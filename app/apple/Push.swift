// Notifications on iOS and macOS. Both Xcode projects compile this file.
#if os(iOS)
  import Flutter
  import UIKit
#else
  import Cocoa
  import FlutterMacOS
#endif
import Network
import Security
import UserNotifications

/// Talks to lib/push/push.dart.
final class Push: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Push()

  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  /// Dart is listening. What came before waits in [token] and [tap].
  private var started = false
  private var token: String?
  /// The token for calls: see Ring.swift.
  private var ringToken: String?
  private var tap: [String: Any]?
  /// The chat on screen, and whose it is.
  private var showing: (session: String, account: String)?

  func rings(_ token: String) {
    ringToken = token
    if started { channel?.invokeMethod("ringToken", arguments: token) }
  }

  /// Before the launch ends, or the tap that started the app is lost.
  func launch() {
    center.delegate = self
    // Up to 0.8.0 this kept the server's address and token, to answer from a
    // notification.
    SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "dispatch.push"] as CFDictionary)
  }

  func attach(_ messenger: FlutterBinaryMessenger) {
    Screen.shared.attach(messenger)
    let channel = FlutterMethodChannel(name: "dispatch/push", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "start":
        self.start(result)
      case "showing":
        let about = call.arguments as? [String: Any]
        self.showing = (about?["session"] as? String).map { ($0, about?["account"] as? String ?? "") }
        #if os(iOS)
          let front = UIApplication.shared.applicationState == .active
        #else
          let front = NSApplication.shared.isActive
        #endif
        if front { self.clearShown() }
        result(nil)
      #if os(iOS)
        case "unsent":
          self.unsent(call.arguments as? [String: Any] ?? [:])
          result(nil)
      #endif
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
        if let ringToken = self.ringToken { self.channel?.invokeMethod("ringToken", arguments: ringToken) }
        if let token = self.token { self.channel?.invokeMethod("token", arguments: token) }
        if let tap = self.tap {
          self.tap = nil
          self.channel?.invokeMethod("tapped", arguments: tap)
        }
      }
    }
  }

  #if os(iOS)
    private var sending = UIBackgroundTaskIdentifier.invalid

    /// Something was written and has not reached the server when the user leaves
    /// the app: asks for time to send it. And has iOS say so in a minute, which
    /// it does even when the app is gone by then. Without accounts all is sent,
    /// or the user is back.
    private func unsent(_ about: [String: Any]) {
      let id = "unsent"
      guard let accounts = about["accounts"] as? [String], !accounts.isEmpty else {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        return rest()
      }
      if sending == .invalid {
        sending = UIApplication.shared.beginBackgroundTask(withName: "Sending") { [weak self] in self?.rest() }
      }
      let note = UNMutableNotificationContent()
      note.title = about["title"] as? String ?? ""
      note.body = about["body"] as? String ?? ""
      note.sound = .default
      note.userInfo = ["kind": id, "session": about["session"] as? String ?? "", "account": about["account"] as? String ?? ""]
      center.add(UNNotificationRequest(identifier: id, content: note, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)))
    }

    private func rest() {
      guard sending != .invalid else { return }
      UIApplication.shared.endBackgroundTask(sending)
      sending = .invalid
    }
  #endif

  func registered(_ data: Data) {
    let token = data.map { String(format: "%02x", $0) }.joined()
    self.token = token
    if started { channel?.invokeMethod("token", arguments: token) }
  }

  func failed(_ error: Error) {
    NSLog("No push token: %@", error.localizedDescription)
  }

  /// The app is in front. Notifications stay until their chat is opened.
  func active() {
    clearShown()
  }

  /// A server before 0.19 doesn't say which account.
  private static func isAbout(_ note: UNNotification, _ session: String, of account: String) -> Bool {
    let info = note.request.content.userInfo
    let its = info["account"] as? String ?? ""
    return (info["session"] as? String ?? "") == session && (its.isEmpty || account.isEmpty || its == account)
  }

  /// Those of the chat on screen, or of the alerts, whose session is empty.
  private func clearShown() {
    guard let showing else { return }
    center.getDeliveredNotifications { all in
      let seen = all.filter { Self.isAbout($0, showing.session, of: showing.account) }
      self.center.removeDeliveredNotifications(withIdentifiers: seen.map(\.request.identifier))
    }
  }

  /// A push without anything to show: a chat was read on another device.
  func silent(_ info: [AnyHashable: Any], done: @escaping () -> Void) {
    guard info["kind"] as? String == "clear", let session = info["session"] as? String else { return done() }
    #if os(iOS)
      // "callend-<the call>-<any>", or "callend-missed-<the call>".
      if let id = info["id"] as? String, id.hasPrefix("callend-") {
        let rest = id.dropFirst(8)
        Ring.shared.stopped(String((rest.hasPrefix("missed-") ? rest.dropFirst(7) : rest).prefix(36)))
      }
    #endif
    center.getDeliveredNotifications { all in
      // With the id of a call only that is over: see client.dart.
      let id = info["id"] as? String ?? ""
      let read = all.filter {
        let about = $0.request.content.userInfo
        guard Self.isAbout($0, session, of: info["account"] as? String ?? "") else { return false }
        guard id.hasPrefix("callend-") else { return true }
        guard let call = about["id"] as? String, call.hasPrefix("call-") else { return false }
        return id.contains(call.dropFirst(5))
      }
      self.center.removeDeliveredNotifications(withIdentifiers: read.map(\.request.identifier))
      DispatchQueue.main.async(execute: done)
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    DispatchQueue.main.async {
      let reading = self.showing.map { !$0.session.isEmpty && Self.isAbout(notification, $0.session, of: $0.account) } ?? false
      done(reading ? [] : [.banner, .list, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let session = info["session"] as? String ?? ""
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return done() }
    let tap = ["kind": info["kind"] as? String ?? "", "session": session, "account": info["account"] as? String ?? ""]
    DispatchQueue.main.async {
      if self.started { self.channel?.invokeMethod("tapped", arguments: tap) } else { self.tap = tap }
      done()
    }
  }
}

/// The screen during a call. Talks to lib/calls/system.dart.
final class Screen {
  static let shared = Screen()
  #if os(macOS)
    private var awake: NSObjectProtocol?
  #endif
  private var network: NWPathMonitor?

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dispatch/call", binaryMessenger: messenger)
    #if os(iOS)
      Ring.shared.launch(channel)
    #endif
    channel.setMethodCallHandler { call, result in
      #if os(iOS)
        if Ring.shared.handle(call, result) { return }
      #endif
      let on = call.arguments as? Bool ?? false
      switch call.method {
      case "awake":
        #if os(iOS)
          UIApplication.shared.isIdleTimerDisabled = on
        #else
          if let awake = self.awake { ProcessInfo.processInfo.endActivity(awake) }
          self.awake = on ? ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "A call") : nil
        #endif
        result(nil)
      case "watches":
        // Tells whether data costs on the network in use, now and when that changes.
        self.network?.cancel()
        self.network = nil
        if on {
          let network = NWPathMonitor()
          network.pathUpdateHandler = { channel.invokeMethod("metered", arguments: $0.isExpensive) }
          network.start(queue: .main)
          self.network = network
        }
        result(nil)
      #if os(iOS)
        case "near":
          // Off at the ear.
          UIDevice.current.isProximityMonitoringEnabled = on
          result(nil)
      #endif
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
