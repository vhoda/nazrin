import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';
import 'cover_placeholder.dart';

/// Spotify-like album header shown above a folder track list.
class AlbumFolderHeader extends StatelessWidget {
  const AlbumFolderHeader({
    super.key,
    required this.coverBytes,
    required this.albumTitle,
    required this.artist,
    required this.totalDurationLabel,
    required this.trackCountLabel,
    required this.onPlayAll,
    this.coverUrl,
    this.coverLoading = false,
  });

  final Uint8List? coverBytes;
  final String? coverUrl;
  final String albumTitle;
  final String artist;
  final String totalDurationLabel;
  final String trackCountLabel;
  final VoidCallback onPlayAll;
  final bool coverLoading;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedOpacity(
      opacity: 1,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: coverLoading &&
                      coverBytes == null &&
                      (coverUrl == null || coverUrl!.isEmpty)
                  ? SizedBox(
                      width: 148,
                      height: 148,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppTheme.missingCover,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : CoverArtView(
                      bytes: coverBytes,
                      url: coverUrl,
                      size: 148,
                      borderRadius: 14,
                      fallbackColor: AppTheme.missingCover,
                    ),
            ),
            const SizedBox(height: 14),
            Text(
              albumTitle,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              artist,
              style: textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                trackCountLabel,
                if (totalDurationLabel.isNotEmpty) totalDurationLabel,
              ].join(' · '),
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: onPlayAll,
                icon: const Icon(Icons.playlist_play_rounded),
                label: Text(s.playAll),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
