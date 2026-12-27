// Brings what the share extension left for the app to lib/share/share.dart.
// Both Xcode projects compile this file.
import UniformTypeIdentifiers

#if os(iOS)
  import Flutter
  import UIKit
  private let becameActive = UIApplication.didBecomeActiveNotification
#else
  import Cocoa
  import FlutterMacOS
  private let becameActive = NSApplication.didBecomeActiveNotification
#endif

enum Share {
  private static var channel: FlutterMethodChannel?

  static func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dispatch/share", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      call.method == "take" ? result(take()) : result(FlutterMethodNotImplemented)
    }
    self.channel = channel
    Links.attach(messenger)
    NotificationCenter.default.addObserver(forName: becameActive, object: nil, queue: .main) { _ in look() }
  }

  /// Tells the Dart side to take what there is.
  static func look() {
    if !Handover.waiting().isEmpty { channel?.invokeMethod("shared", arguments: nil) }
  }

  private static func take() -> [String: Any]? {
    let manager = FileManager.default
    var texts: [String] = []
    var files: [[String: String]] = []
    for shared in Handover.waiting() {
      let parts = (try? manager.contentsOfDirectory(at: shared, includingPropertiesForKeys: nil)) ?? []
      for part in parts.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        if part.lastPathComponent == "text.txt" {
          if let text = try? String(contentsOf: part, encoding: .utf8) { texts.append(text) }
          continue
        }
        // To a folder of the app's own, which the system empties.
        let own = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard (try? manager.moveItem(at: part, to: own)) != nil,
          let file = try? manager.contentsOfDirectory(at: own, includingPropertiesForKeys: nil).first
        else { continue }
        var found = ["path": file.path]
        found["mime"] = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
        files.append(found)
      }
      try? manager.removeItem(at: shared)
    }
    return texts.isEmpty && files.isEmpty ? nil : ["text": texts.joined(separator: "\n"), "files": files]
  }
}

/// The invitation that opened the app, kept until lib/chat/sign_up.dart takes it.
enum Links {
  private static var channel: FlutterMethodChannel?
  private static var waiting: String?

  static func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dispatch/links", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "take" else { return result(FlutterMethodNotImplemented) }
      result(waiting)
      waiting = nil
    }
    self.channel = channel
  }

  static func opened(_ urls: [URL]) {
    guard let link = urls.first(where: { $0.host == "invite" }) else { return }
    waiting = link.absoluteString
    channel?.invokeMethod("opened", arguments: nil)
  }
}
