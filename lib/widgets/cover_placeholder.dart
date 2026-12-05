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
    this.formatBadge,
    this.allowPreviousBlur = true,
  });

  final List<int>? bytes;
  final List<int>? previousBytes;
  final double size;
  final double borderRadius;
  final Color fallbackColor;

  /// Extension without or with dot, e.g. `flac` / `.xm`.
  final String? formatBadge;

  /// When false (modules), skip blurred previous art and show solid fallback + pill.
  final bool allowPreviousBlur;

  @override
  Widget build(BuildContext context) {
    Uint8List? asBytes(List<int>? source) {
      if (source == null || source.isEmpty) return null;
      return source is Uint8List ? source : Uint8List.fromList(source);
    }

    final current = asBytes(bytes);
    final previous = allowPreviousBlur ? asBytes(previousBytes) : null;
    final showBadge =
        current == null &&
        previous == null &&
        (formatBadge != null && formatBadge!.trim().isNotEmpty);
    final badge = _normalizeBadge(formatBadge);
    final showBlur = previous != null;
    final noteSize = (size * 0.28).clamp(18.0, 96.0);
    final pad = (size * 0.06).clamp(6.0, 16.0);
    final blurSigma = size > 120 ? 12.0 : 7.0;
    final cacheW = size > 120 ? 512 : 128;

    return RepaintBoundary(
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(borderRadius),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              const ColoredBox(color: AppTheme.missingCover),
              if (fallbackColor != AppTheme.missingCover)
                ColoredBox(color: fallbackColor),
              // Blurred previous: fades out as the new cover arrives.
              if (showBlur)
                AnimatedOpacity(
                  opacity: current == null ? 1 : 0,
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: blurSigma,
                          sigmaY: blurSigma,
                          tileMode: TileMode.decal,
                        ),
                        child: Image.memory(
                          previous,
                          fit: BoxFit.cover,
                          width: size,
                          height: size,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          cacheWidth: size > 120 ? 256 : 96,
                        ),
                      ),
                      ColoredBox(color: Colors.black.withValues(alpha: 0.22)),
                    ],
                  ),
                ),
              // New cover: fade + slight scale in from blur.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 480),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  );
                  return FadeTransition(
                    opacity: curved,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 1.04, end: 1).animate(curved),
                      child: child,
                    ),
                  );
                },
                child: current != null
                    ? Image.memory(
                        current,
                        key: ValueKey<int>(current.hashCode),
                        fit: BoxFit.cover,
                        width: size,
                        height: size,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        cacheWidth: cacheW,
                      )
                    : (!showBlur
                        ? KeyedSubtree(
                            key: const ValueKey('empty'),
                            child: Center(
                              child: Icon(
                                Icons.music_note_rounded,
                                color: Colors.white38,
                                size: noteSize,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('waiting'))),
              ),
              if (showBadge && badge.isNotEmpty)
                Positioned(
                  right: pad,
                  bottom: pad,
                  child: _FormatPill(label: badge, compact: size < 72),
                ),
            ],
          ),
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
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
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
