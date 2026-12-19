import Flutter
import UIKit

@_silgen_name("nazrin_openmpt_anchor")
func nazrinOpenmptAnchor()

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Keep OpenMPTBridge.o + libopenmpt linked for Dart FFI.
    nazrinOpenmptAnchor()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LocalFolderPlugin") {
      LocalFolderPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "InstagramStoryPlugin") {
      InstagramStoryPlugin.register(with: registrar)
    }
  }
}
