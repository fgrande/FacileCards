import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // "Apri con FacileCards" ad app chiusa: il file arriva con l'apertura.
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    for context in connectionOptions.urlContexts where context.url.isFileURL {
      SystemChannel.shared.receive(context.url)
    }
    // Aperta da un'azione rapida (tessera preferita) ad app chiusa.
    if let item = connectionOptions.shortcutItem {
      _ = SystemChannel.shared.receive(item)
    }
  }

  // Azione rapida con l'app già aperta.
  override func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    completionHandler(SystemChannel.shared.receive(shortcutItem))
  }

  // Con l'app già aperta.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    for context in URLContexts where context.url.isFileURL {
      SystemChannel.shared.receive(context.url)
    }
  }
}
