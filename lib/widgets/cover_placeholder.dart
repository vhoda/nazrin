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
    this.loading = false,
  });

  final List<int>? bytes;
  final List<int>? previousBytes;
  final double size;
  final double borderRadius;
  final Color fallbackColor;
  final String? formatBadge;
  final bool allowPreviousBlur;

  /// Show spinner overlay while the next cover / track settles.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    Uint8List? asBytes(List<int>? source) {
      if (source == null || source.isEmpty) return null;
      return source is Uint8List ? source : Uint8List.fromList(source);
    }

    final current = asBytes(bytes);
    final previous = allowPreviousBlur ? asBytes(previousBytes) : null;
    final showBadge = current == null &&
        previous == null &&
        !loading &&
        (formatBadge != null && formatBadge!.trim().isNotEmpty);
    final badge = _normalizeBadge(formatBadge);
    final showBlur = previous != null;
    final noteSize = (size * 0.28).clamp(18.0, 96.0);
    final pad = (size * 0.06).clamp(6.0, 16.0);
    final blurSigma = size > 120 ? 14.0 : 8.0;
    final cacheW = size > 120 ? 512 : 128;
    final waiting = loading || (current == null && showBlur);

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
              // Blurred previous stays visible the whole time we're waiting.
              if (showBlur)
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
              if (showBlur)
                ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
              // New cover fades in over the blur.
              AnimatedOpacity(
                opacity: current != null && !loading ? 1 : 0,
                duration: const Duration(milliseconds: 480),
                curve: Curves.easeOutCubic,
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
                    : const SizedBox.shrink(),
              ),
              if (!showBlur && current == null)
                Center(
                  child: Icon(
                    Icons.music_note_rounded,
                    color: Colors.white38,
                    size: noteSize,
                  ),
                ),
              if (waiting)
                Center(
                  child: SizedBox(
                    width: size > 120 ? 36 : 22,
                    height: size > 120 ? 36 : 22,
                    child: CircularProgressIndicator(
                      strokeWidth: size > 120 ? 3 : 2.2,
                      color: AppTheme.playerPrimarySoft,
                    ),
                  ),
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
