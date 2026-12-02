import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class CoverArtView extends StatelessWidget {
  const CoverArtView({
    super.key,
    this.bytes,
    this.size = 56,
    this.borderRadius = 14,
  });

  final Uint8List? bytes;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: 0.85),
            AppTheme.nowPlayingAmber.withValues(alpha: 0.75),
          ],
        ),
        image: bytes == null
            ? null
            : DecorationImage(
                image: MemoryImage(bytes!),
                fit: BoxFit.cover,
              ),
      ),
      child: bytes == null
          ? Icon(
              Icons.music_note_rounded,
              color: scheme.onPrimary,
              size: size * 0.42,
            )
          : null,
    );
  }
}
