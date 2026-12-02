import 'dart:typed_data';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class CoverArtView extends StatelessWidget {
  const CoverArtView({
    super.key,
    this.bytes,
    this.previousBytes,
    this.size = 56,
    this.borderRadius = 14,
    this.fallbackColor = AppTheme.missingCover,
    this.usePlayerPalette = false,
  });

  final List<int>? bytes;
  final List<int>? previousBytes;
  final double size;
  final double borderRadius;
  final Color fallbackColor;
  final bool usePlayerPalette;

  @override
  Widget build(BuildContext context) {
    final gradientColors = [
      AppTheme.playerPrimary,
      AppTheme.playerPrimaryDark,
    ];

    Uint8List? asBytes(List<int>? source) {
      if (source == null || source.isEmpty) return null;
      return source is Uint8List ? source : Uint8List.fromList(source);
    }

    final current = asBytes(bytes);
    final previous = asBytes(previousBytes);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (previous != null && current == null)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Image.memory(previous, fit: BoxFit.cover),
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 380),
              child: current != null
                  ? Image.memory(
                      current,
                      key: ValueKey(current.hashCode),
                      fit: BoxFit.cover,
                      width: size,
                      height: size,
                    )
                  : Container(
                      key: const ValueKey('fallback'),
                      decoration: BoxDecoration(
                        color: previous != null
                            ? null
                            : (usePlayerPalette ? null : fallbackColor),
                        gradient: previous != null || !usePlayerPalette
                            ? null
                            : LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: gradientColors,
                              ),
                      ),
                      child: previous != null
                          ? null
                          : (usePlayerPalette
                              ? Icon(
                                  Icons.music_note_rounded,
                                  color: Colors.white70,
                                  size: size * 0.42,
                                )
                              : null),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
