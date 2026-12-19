import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../widgets/story_share_card.dart';
import 'player_controller.dart';

enum StoryShareResult {
  shared,
  appIdMissing,
  instagramMissing,
  nothingPlaying,
  failed,
}

/// Instagram Stories share (iOS pasteboard + `instagram-stories://`).
class InstagramStoryShare {
  InstagramStoryShare._();

  /// Meta (Facebook) App ID. Instagram rejects Stories shares without it.
  static const facebookAppId = '1889696855370351';

  static const _channel = MethodChannel('nazrin/instagram_story');

  static bool get isSupported => !kIsWeb && Platform.isIOS;

  static Future<StoryShareResult> shareNowPlaying(
    PlayerController player,
  ) async {
    if (!isSupported) return StoryShareResult.failed;
    final appId = facebookAppId.trim();
    if (appId.isEmpty) return StoryShareResult.appIdMissing;

    final title = player.displayTitle.trim();
    if (title.isEmpty) return StoryShareResult.nothingPlaying;

    try {
      if (await _channel.invokeMethod<bool>('isAvailable') != true) {
        return StoryShareResult.instagramMissing;
      }

      final isModule = player.isCurrentModule;
      final cover = isModule ? null : await _coverBytes(player);
      final data = StoryCardData(
        title: title,
        artist: player.displayArtist.trim(),
        coverBytes: cover,
        formatBadge: (isModule || cover == null) ? player.formatBadge : null,
      );
      final background = await StoryShareCard.renderBackground(data);
      final sticker = await StoryShareCard.renderSticker(data);

      final opened = await _channel.invokeMethod<bool>('share', {
        'appId': appId,
        'background': background,
        'sticker': sticker,
      });
      return opened == true
          ? StoryShareResult.shared
          : StoryShareResult.instagramMissing;
    } on PlatformException catch (e) {
      if (e.code == 'instagram_missing') {
        return StoryShareResult.instagramMissing;
      }
      debugPrint('Stories share failed: ${e.code} ${e.message}');
      return StoryShareResult.failed;
    } catch (e) {
      debugPrint('Stories share failed: $e');
      return StoryShareResult.failed;
    }
  }

  static Future<Uint8List?> _coverBytes(PlayerController player) async {
    final bytes = player.coverBytes;
    if (bytes != null && bytes.isNotEmpty) return bytes;
    final url = player.coverUrl?.trim();
    if (url == null ||
        !(url.startsWith('https://') || url.startsWith('http://'))) {
      return null;
    }
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}
