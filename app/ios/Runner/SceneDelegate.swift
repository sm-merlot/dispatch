import Flutter
import UIKit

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
    Links.opened(connectionOptions.urlContexts.map(\.url))
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  /// From the share extension, or the page of an invitation. The app may have been in front already.
  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    Share.look()
    Links.opened(contexts.map(\.url))
    super.scene(scene, openURLContexts: contexts)
  }
}

/// Files dragged in from other apps, on the iPad: share/drops.dart shows them
/// and takes them.
final class Drops: NSObject, UIDropInteractionDelegate {
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dispatch/drops", binaryMessenger: messenger)
  }

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    // What is dragged within the app is none of this.
    session.localDragSession == nil && session.items.contains { $0.itemProvider.file != nil }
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
    let items = session.items.compactMap { item in item.itemProvider.file.map { (item.itemProvider, $0) } }
    var files = [[String: String]?](repeating: nil, count: items.count)
    let all = DispatchGroup()
    for (i, (provider, type)) in items.enumerated() {
      all.enter()
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      provider.copy(type, into: folder) { copy in
        DispatchQueue.main.async {
          if let copy {
            var file = ["path": copy.path]
            file["mime"] = type.preferredMIMEType
            files[i] = file
          }
          all.leave()
        }
      }
    }
    all.notify(queue: .main) { [channel] in
      channel.invokeMethod("dropped", arguments: files.compactMap { $0 })
    }
  }
}
