import Flutter
import UIKit

/// Hands a background + sticker PNG to Instagram Stories through the pasteboard.
final class InstagramStoryPlugin: NSObject, FlutterPlugin {
  private static let storiesScheme = "instagram-stories://share"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "nazrin/instagram_story",
      binaryMessenger: registrar.messenger()
    )
    let instance = InstagramStoryPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      guard let url = URL(string: Self.storiesScheme) else {
        result(false)
        return
      }
      result(UIApplication.shared.canOpenURL(url))
    case "share":
      share(arguments: call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func share(arguments: Any?, result: @escaping FlutterResult) {
    guard
      let args = arguments as? [String: Any],
      let appId = (args["appId"] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !appId.isEmpty,
      let background = args["background"] as? FlutterStandardTypedData,
      let sticker = args["sticker"] as? FlutterStandardTypedData
    else {
      result(
        FlutterError(
          code: "bad_args",
          message: "appId, background and sticker required",
          details: nil
        )
      )
      return
    }

    var components = URLComponents(string: Self.storiesScheme)
    components?.queryItems = [URLQueryItem(name: "source_application", value: appId)]
    guard let url = components?.url, UIApplication.shared.canOpenURL(url) else {
      result(
        FlutterError(
          code: "instagram_missing",
          message: "Instagram is not installed",
          details: nil
        )
      )
      return
    }

    let items: [[String: Any]] = [[
      "com.instagram.sharedSticker.backgroundImage": background.data,
      "com.instagram.sharedSticker.stickerImage": sticker.data,
    ]]
    UIPasteboard.general.setItems(
      items,
      options: [.expirationDate: Date().addingTimeInterval(60 * 5)]
    )
    UIApplication.shared.open(url, options: [:]) { opened in
      result(opened)
    }
  }
}
