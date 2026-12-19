import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Discord Rich Presence preferences (Windows/desktop).
class DiscordPresenceSettings extends ChangeNotifier {
  DiscordPresenceSettings._();
  static final DiscordPresenceSettings instance = DiscordPresenceSettings._();

  bool enabled = false;
  /// Discord Application ID from https://discord.com/developers/applications
  String applicationId = '';
  bool _ready = false;

  bool get hasApplicationId => applicationId.trim().isNotEmpty;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'nazrin_discord_presence.json'));
  }

  Future<void> ensureLoaded() async {
    if (_ready) return;
    try {
      final file = await _file();
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          enabled = raw['enabled'] == true;
          applicationId = '${raw['applicationId'] ?? ''}'.trim();
        }
      }
    } catch (_) {}
    _ready = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    enabled = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setApplicationId(String value) async {
    applicationId = value.trim();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'enabled': enabled,
          'applicationId': applicationId,
        }),
        flush: true,
      );
    } catch (_) {}
  }
}
