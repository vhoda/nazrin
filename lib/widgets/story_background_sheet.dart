import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';
import 'story_share_card.dart';

class StoryBackgroundChoice {
  const StoryBackgroundChoice.cover()
      : photoBytes = null,
        fit = StoryBackgroundFit.enlarged;

  const StoryBackgroundChoice.photo({
    required this.photoBytes,
    required this.fit,
  });

  final Uint8List? photoBytes;
  final StoryBackgroundFit fit;

  bool get usesPhoto => photoBytes != null && photoBytes!.isNotEmpty;
}

/// Asks for cover vs camera-roll background, then normal vs enlarged fit.
/// Returns `null` when the user cancels the whole share.
Future<StoryBackgroundChoice?> askStoryBackground(BuildContext context) async {
  final s = AppStrings.of(context);
  final usePhoto = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppTheme.missingCover,
    showDragHandle: true,
    shape: AppTheme.sheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.storyBackgroundTitle,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: CircleAvatar(
                  backgroundColor: AppTheme.playerPrimary.withValues(alpha: 0.2),
                  child: const Icon(
                    Icons.album_rounded,
                    color: AppTheme.playerPrimarySoft,
                  ),
                ),
                title: Text(s.storyBackgroundCover),
                subtitle: Text(s.storyBackgroundCoverHint),
                onTap: () => Navigator.pop(ctx, false),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: CircleAvatar(
                  backgroundColor: AppTheme.playerPrimary.withValues(alpha: 0.2),
                  child: const Icon(
                    Icons.photo_library_rounded,
                    color: AppTheme.playerPrimarySoft,
                  ),
                ),
                title: Text(s.storyBackgroundPhoto),
                subtitle: Text(s.storyBackgroundPhotoHint),
                onTap: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (usePhoto == null) return null;
  if (!usePhoto) return const StoryBackgroundChoice.cover();
  if (!context.mounted) return null;

  Uint8List? photo;
  try {
    photo = await _pickPhoto();
  } catch (e) {
    debugPrint('Stories photo pick failed: $e');
    photo = null;
  }
  if (photo == null || photo.isEmpty) {
    // Cancel or unreadable file: keep sharing with the cover.
    return const StoryBackgroundChoice.cover();
  }
  if (!context.mounted) {
    return StoryBackgroundChoice.photo(
      photoBytes: photo,
      fit: StoryBackgroundFit.enlarged,
    );
  }

  final fit = await showModalBottomSheet<StoryBackgroundFit>(
    context: context,
    backgroundColor: AppTheme.missingCover,
    showDragHandle: true,
    shape: AppTheme.sheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.storyPhotoFitTitle,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: CircleAvatar(
                  backgroundColor: AppTheme.playerPrimary.withValues(alpha: 0.2),
                  child: const Icon(
                    Icons.fit_screen_rounded,
                    color: AppTheme.playerPrimarySoft,
                  ),
                ),
                title: Text(s.storyPhotoFitNormal),
                subtitle: Text(s.storyPhotoFitNormalHint),
                onTap: () => Navigator.pop(ctx, StoryBackgroundFit.normal),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: CircleAvatar(
                  backgroundColor: AppTheme.playerPrimary.withValues(alpha: 0.2),
                  child: const Icon(
                    Icons.zoom_out_map_rounded,
                    color: AppTheme.playerPrimarySoft,
                  ),
                ),
                title: Text(s.storyPhotoFitEnlarged),
                subtitle: Text(s.storyPhotoFitEnlargedHint),
                onTap: () => Navigator.pop(ctx, StoryBackgroundFit.enlarged),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (fit == null) return null;
  return StoryBackgroundChoice.photo(photoBytes: photo, fit: fit);
}

Future<Uint8List?> _pickPhoto() async {
  final file = await FilePicker.pickFile(type: FileType.image);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) return null;
  return bytes;
}
