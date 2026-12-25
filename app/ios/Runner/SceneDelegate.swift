import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var engine: FlutterEngine? { (UIApplication.shared.delegate as? AppDelegate)?.engine }

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    if let scene = scene as? UIWindowScene, let engine {
      // The one of a screen that is gone.
      engine.viewController = nil
      let window = UIWindow(windowScene: scene)
      window.rootViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
      self.window = window
      window.makeKeyAndVisible()
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }
}
