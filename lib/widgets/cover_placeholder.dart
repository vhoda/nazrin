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
    this.formatBadge,
    this.allowPreviousBlur = true,
  });

  final List<int>? bytes;
  final List<int>? previousBytes;
  final double size;
  final double borderRadius;
  final Color fallbackColor;
  final bool usePlayerPalette;
  /// Extension without or with dot, e.g. `flac` / `.xm`.
  final String? formatBadge;
  /// When false (modules), skip blurred previous art and show solid fallback + pill.
  final bool allowPreviousBlur;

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
    final previous =
        allowPreviousBlur ? asBytes(previousBytes) : null;
    final showBadge = current == null &&
        (formatBadge != null && formatBadge!.trim().isNotEmpty);
    final badge = _normalizeBadge(formatBadge);
    final showBlur = previous != null && current == null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showBlur)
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
                      key: ValueKey(showBlur ? 'blur-fallback' : 'fallback'),
                      decoration: BoxDecoration(
                        color: showBlur
                            ? Colors.black.withValues(alpha: 0.2)
                            : fallbackColor,
                        gradient: showBlur
                            ? null
                            : (usePlayerPalette
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: gradientColors,
                                  )
                                : null),
                      ),
                      child: showBlur
                          ? null
                          : Icon(
                              Icons.music_note_rounded,
                              color: usePlayerPalette
                                  ? Colors.white70
                                  : Colors.white38,
                              size: size * 0.36,
                            ),
                    ),
            ),
            if (showBadge && badge.isNotEmpty)
              Positioned(
                right: size * 0.06,
                bottom: size * 0.06,
                child: _FormatPill(label: badge, compact: size < 72),
              ),
          ],
        ),
      ),
    );
  }

  static String _normalizeBadge(String? raw) {
    if (raw == null) return '';
    var value = raw.trim().toLowerCase();
    if (value.isEmpty || value == '.') return '';
    if (!value.startsWith('.')) value = '.$value';
    if (value.length > 8 && value.contains('/')) {
      value = '.${value.split('/').last}';
    }
    if (value == '.' || value.length < 3) return '';
    return value;
  }
}

class _FormatPill extends StatelessWidget {
  const _FormatPill({required this.label, required this.compact});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppTheme.playerPrimarySoft.withValues(alpha: 0.55),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppTheme.playerPrimarySoft,
          fontSize: compact ? 10 : 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
          height: 1,
        ),
      ),
    );
  }
}
