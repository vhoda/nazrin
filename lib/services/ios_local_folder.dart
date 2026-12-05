import 'dart:io';

import 'package:flutter/services.dart';

/// iOS security-scoped folder access (UIDocumentPicker + bookmarks).
class IosLocalFolder {
  IosLocalFolder._();

  static const _channel = MethodChannel('nazrin/local_folder');

  static bool get isSupported => Platform.isIOS;

  /// Opens the system folder picker. Returns path + bookmark, or null if cancelled.
  static Future<({String path, String name, String bookmark})?> pickDirectory() async {
    if (!isSupported) return null;
    final raw = await _channel.invokeMethod<dynamic>('pickDirectory');
    if (raw is! Map) return null;
    final path = '${raw['path'] ?? ''}'.trim();
    final bookmark = '${raw['bookmark'] ?? ''}'.trim();
    if (path.isEmpty || bookmark.isEmpty) return null;
    final name = '${raw['name'] ?? ''}'.trim();
    return (
      path: path,
      name: name.isEmpty ? 'Local' : name,
      bookmark: bookmark,
    );
  }

  /// Resolves bookmark and calls startAccessingSecurityScopedResource.
  /// Returns refreshed bookmark when iOS marks it stale.
  static Future<({String path, String bookmark})?> startAccess(String bookmark) async {
    if (!isSupported || bookmark.trim().isEmpty) return null;
    final raw = await _channel.invokeMethod<dynamic>('startAccess', {
      'bookmark': bookmark,
    });
    if (raw is! Map || raw['ok'] != true) return null;
    final path = '${raw['path'] ?? ''}'.trim();
    final next = '${raw['bookmark'] ?? bookmark}'.trim();
    if (path.isEmpty) return null;
    return (path: path, bookmark: next);
  }

  static Future<void> stopAccess(String path) async {
    if (!isSupported || path.trim().isEmpty) return;
    try {
      await _channel.invokeMethod<void>('stopAccess', {'path': path});
    } catch (_) {}
  }
}
