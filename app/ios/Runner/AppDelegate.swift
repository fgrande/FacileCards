import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Funzioni di sistema nostre (SystemChannel.swift), come MainActivity.kt.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FacileCardsSystem") {
      SystemChannel.shared.register(messenger: registrar.messenger())
    }
  }
}
