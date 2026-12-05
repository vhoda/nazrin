import Flutter
import UIKit
import UniformTypeIdentifiers

/// Picks folders via UIDocumentPicker and keeps security-scoped bookmarks
/// so Directory.list / File I/O work after the picker closes and across launches.
final class LocalFolderPlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
  private var pendingResult: FlutterResult?
  private var accessedRoots: [String: URL] = [:]

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "nazrin/local_folder",
      binaryMessenger: registrar.messenger()
    )
    let instance = LocalFolderPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickDirectory":
      pickDirectory(result: result)
    case "startAccess":
      guard
        let args = call.arguments as? [String: Any],
        let bookmarkBase64 = args["bookmark"] as? String
      else {
        result(
          FlutterError(
            code: "bad_args",
            message: "bookmark required",
            details: nil
          )
        )
        return
      }
      result(startAccess(bookmarkBase64: bookmarkBase64))
    case "stopAccess":
      guard
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String
      else {
        result(nil)
        return
      }
      stopAccess(path: path)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pickDirectory(result: @escaping FlutterResult) {
    if pendingResult != nil {
      result(
        FlutterError(
          code: "busy",
          message: "Picker already open",
          details: nil
        )
      )
      return
    }
    pendingResult = result

    let picker: UIDocumentPickerViewController
    if #available(iOS 14.0, *) {
      picker = UIDocumentPickerViewController(
        forOpeningContentTypes: [UTType.folder]
      )
    } else {
      picker = UIDocumentPickerViewController(
        documentTypes: ["public.folder"],
        in: .open
      )
    }
    picker.delegate = self
    picker.allowsMultipleSelection = false
    picker.directoryURL = nil

    guard let presenter = topViewController() else {
      pendingResult = nil
      result(
        FlutterError(
          code: "no_ui",
          message: "No view controller to present picker",
          details: nil
        )
      )
      return
    }
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingResult?(nil)
    pendingResult = nil
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    defer { pendingResult = nil }
    guard let url = urls.first else {
      pendingResult?(nil)
      return
    }

    let accessing = url.startAccessingSecurityScopedResource()
    defer {
      if accessing {
        url.stopAccessingSecurityScopedResource()
      }
    }

    do {
      // iOS security-scoped folder bookmarks use empty creation options.
      let bookmark = try url.bookmarkData(
        options: [],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      let payload: [String: Any] = [
        "path": url.path,
        "name": url.lastPathComponent,
        "bookmark": bookmark.base64EncodedString(),
      ]
      // Keep access alive for immediate browse after pick.
      _ = startAccess(bookmarkBase64: bookmark.base64EncodedString())
      pendingResult?(payload)
    } catch {
      pendingResult?(
        FlutterError(
          code: "bookmark_failed",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  private func startAccess(bookmarkBase64: String) -> [String: Any]? {
    guard let data = Data(base64Encoded: bookmarkBase64) else {
      return nil
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      // If already accessing this path, reuse.
      if accessedRoots[url.path] != nil {
        return [
          "path": url.path,
          "bookmark": bookmarkBase64,
          "ok": true,
        ]
      }
      guard url.startAccessingSecurityScopedResource() else {
        return nil
      }
      accessedRoots[url.path] = url
      var bookmarkOut = bookmarkBase64
      if isStale {
        if let refreshed = try? url.bookmarkData(
          options: [],
          includingResourceValuesForKeys: nil,
          relativeTo: nil
        ) {
          bookmarkOut = refreshed.base64EncodedString()
        }
      }
      return [
        "path": url.path,
        "bookmark": bookmarkOut,
        "ok": true,
      ]
    } catch {
      return nil
    }
  }

  private func stopAccess(path: String) {
    if let url = accessedRoots.removeValue(forKey: path) {
      url.stopAccessingSecurityScopedResource()
      return
    }
    // Path may differ slightly; stop any matching suffix/prefix.
    let matches = accessedRoots.keys.filter {
      path.hasPrefix($0) || $0.hasPrefix(path)
    }
    for key in matches {
      accessedRoots.removeValue(forKey: key)?.stopAccessingSecurityScopedResource()
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let window = scenes
      .flatMap { $0.windows }
      .first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
