import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../widgets/story_share_card.dart';
import 'player_controller.dart';
import 'story_audio_clip.dart';

enum StoryShareResult {
  shared,
  sharedWithoutAudio,
  appIdMissing,
  instagramMissing,
  nothingPlaying,
  failed,
}

/// Instagram Stories share (iOS pasteboard + `instagram-stories://`).
/// Background is a ~10 s video with the track audio when it can be cut,
/// otherwise the still blurred cover.
class InstagramStoryShare {
  InstagramStoryShare._();

  /// Meta (Facebook) App ID. Instagram rejects Stories shares without it.
  static const facebookAppId = '1889696855370351';

  static const _channel = MethodChannel('nazrin/instagram_story');

  static bool get isSupported => !kIsWeb && Platform.isIOS;

  /// [detail] explains why the audio was dropped (sharedWithoutAudio).
  static Future<({StoryShareResult result, String? detail, bool backgroundFallback})>
      shareNowPlaying(
    PlayerController player, {
    bool withAudio = true,
    Uint8List? customBackground,
    StoryBackgroundFit photoFit = StoryBackgroundFit.enlarged,
  }) async {
    ({StoryShareResult result, String? detail, bool backgroundFallback}) only(
      StoryShareResult r,
    ) =>
        (result: r, detail: null, backgroundFallback: false);

    if (!isSupported) return only(StoryShareResult.failed);
    final appId = facebookAppId.trim();
    if (appId.isEmpty) return only(StoryShareResult.appIdMissing);

    final title = player.displayTitle.trim();
    if (title.isEmpty) return only(StoryShareResult.nothingPlaying);

    final clipStart = StoryAudioClip.startFor(
      player.positionListenable.value,
      player.duration,
    );
    try {
      if (await _channel.invokeMethod<bool>('isAvailable') != true) {
        return only(StoryShareResult.instagramMissing);
      }

      final isModule = player.isCurrentModule;
      final cover = isModule ? null : await _coverBytes(player);
      final data = StoryCardData(
        title: title,
        artist: player.displayArtist.trim(),
        coverBytes: cover,
        formatBadge: (isModule || cover == null) ? player.formatBadge : null,
      );
      var backgroundFallback = false;
      late final Uint8List background;
      if (customBackground != null && customBackground.isNotEmpty) {
        try {
          background = await StoryShareCard.renderPhotoBackground(
            customBackground,
            fit: photoFit,
          );
        } catch (e) {
          debugPrint('Stories custom background failed: $e');
          background = await StoryShareCard.renderBackground(data);
          backgroundFallback = true;
        }
      } else {
        background = await StoryShareCard.renderBackground(data);
      }
      final sticker = await StoryShareCard.renderSticker(data);

      // Audio is optional: on failure the story falls back to a still image.
      File? video;
      String? audioError;
      if (withAudio) {
        try {
          final made = await StoryAudioClip.makeVideo(
            player,
            background: background,
            start: clipStart,
          ).timeout(const Duration(seconds: 60));
          video = made.video;
          audioError = made.error;
        } on TimeoutException {
          audioError = 'tiempo agotado';
        } catch (e) {
          audioError = '$e';
        }
        if (audioError != null) debugPrint('Stories audio failed: $audioError');
      }

      final opened = await _channel.invokeMethod<bool>('share', {
        'appId': appId,
        'background': background,
        'sticker': sticker,
        if (video != null) 'videoPath': video.path,
      });
      if (opened != true) return only(StoryShareResult.instagramMissing);
      if (!withAudio || video != null) {
        return (
          result: StoryShareResult.shared,
          detail: null,
          backgroundFallback: backgroundFallback,
        );
      }
      return (
        result: StoryShareResult.sharedWithoutAudio,
        detail: audioError,
        backgroundFallback: backgroundFallback,
      );
    } on PlatformException catch (e) {
      if (e.code == 'instagram_missing') {
        return only(StoryShareResult.instagramMissing);
      }
      debugPrint('Stories share failed: ${e.code} ${e.message}');
      return only(StoryShareResult.failed);
    } catch (e) {
      debugPrint('Stories share failed: $e');
      return only(StoryShareResult.failed);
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
