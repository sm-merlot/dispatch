import Flutter
import UIKit
import UniformTypeIdentifiers

class SceneDelegate: FlutterSceneDelegate {
  private var drops: Drops?
  private var engine: FlutterEngine? { (UIApplication.shared.delegate as? AppDelegate)?.engine }

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    if let scene = scene as? UIWindowScene, let engine {
      // The one of a screen that is gone.
      engine.viewController = nil
      let window = UIWindow(windowScene: scene)
      let screen = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
      window.rootViewController = screen
      let drops = Drops(engine.binaryMessenger)
      screen.view.addInteraction(UIDropInteraction(delegate: drops))
      self.drops = drops
      self.window = window
      window.makeKeyAndVisible()
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }
}

/// Files dragged in from other apps, on the iPad: share/drops.dart shows them
/// and takes them.
final class Drops: NSObject, UIDropInteractionDelegate {
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dispatch/drops", binaryMessenger: messenger)
  }

  /// What to load of an item: nil for a link or a piece of text, which are no
  /// files. The best type comes first; a link has its address as text as well.
  private static func file(_ item: UIDragItem) -> UTType? {
    let from = item.itemProvider
    guard let type = from.registeredTypeIdentifiers.lazy.compactMap({ UTType($0) }).first(where: { $0.conforms(to: .data) && $0 != .fileURL }),
      !type.conforms(to: .url)
    else { return nil }
    return type.conforms(to: .text) && type != .vCard && from.suggestedName == nil ? nil : type
  }

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    // What is dragged within the app is none of this.
    session.localDragSession == nil && session.items.contains { Self.file($0) != nil }
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
    channel.invokeMethod("over", arguments: nil)
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
    UIDropProposal(operation: .copy)
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
    channel.invokeMethod("left", arguments: nil)
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
    channel.invokeMethod("left", arguments: nil)
  }

  func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    let items = session.items.compactMap { item in Self.file(item).map { (item.itemProvider, $0) } }
    var files = [[String: String]?](repeating: nil, count: items.count)
    let all = DispatchGroup()
    for (i, (provider, type)) in items.enumerated() {
      all.enter()
      provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        // It is gone after this: a copy, in a folder of its own to keep its name.
        var file: [String: String]?
        if let url {
          let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
          let copy = folder.appendingPathComponent(url.lastPathComponent)
          if (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
            (try? FileManager.default.copyItem(at: url, to: copy)) != nil {
            file = ["path": copy.path]
            file?["mime"] = type.preferredMIMEType
          }
        }
        DispatchQueue.main.async {
          files[i] = file
          all.leave()
        }
      }
    }
    all.notify(queue: .main) { [channel] in
      channel.invokeMethod("dropped", arguments: files.compactMap { $0 })
    }
  }
}
