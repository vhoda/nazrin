import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class CoverArtView extends StatelessWidget {
  const CoverArtView({
    super.key,
    this.bytes,
    this.previousBytes,
    this.url,
    this.previousUrl,
    this.size = 56,
    this.borderRadius = 14,
    this.fallbackColor = AppTheme.missingCover,
    this.formatBadge,
    this.allowPreviousBlur = true,
  });

  final List<int>? bytes;
  final List<int>? previousBytes;
  /// HTTPS public cover — used when bytes are not yet available.
  final String? url;
  final String? previousUrl;
  final double size;
  final double borderRadius;
  final Color fallbackColor;
  final String? formatBadge;
  final bool allowPreviousBlur;

  @override
  Widget build(BuildContext context) {
    Uint8List? asBytes(List<int>? source) {
      if (source == null || source.isEmpty) return null;
      return source is Uint8List ? source : Uint8List.fromList(source);
    }

    final currentBytes = asBytes(bytes);
    final previousBytesDecoded =
        allowPreviousBlur ? asBytes(previousBytes) : null;
    final currentUrl = _validUrl(url);
    final previousUrlValid =
        allowPreviousBlur ? _validUrl(previousUrl) : null;
    // Prefer memory bytes (survive minimize) over Image.network.
    final hasCurrent = currentBytes != null || currentUrl != null;
    final hasPrevious =
        previousBytesDecoded != null || previousUrlValid != null;
    final showBadge = !hasCurrent &&
        !hasPrevious &&
        (formatBadge != null && formatBadge!.trim().isNotEmpty);
    final badge = _normalizeBadge(formatBadge);
    final showBlur = hasPrevious;
    final waiting = showBlur && !hasCurrent;
    final noteSize = (size * 0.28).clamp(18.0, 96.0);
    final pad = (size * 0.06).clamp(6.0, 16.0);
    // Full fidelity for player/album art. Tiny list thumbs only: decode at
    // physical pixels so we don't hold 3000×3000 bitmaps for a 44px tile.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final int? decodeW = size >= 120 ? null : (size * dpr).round().clamp(64, 256);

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
              if (showBlur && waiting)
                _coverImage(
                  url: previousBytesDecoded == null ? previousUrlValid : null,
                  bytes: previousBytesDecoded,
                  size: size,
                  cacheW: decodeW,
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: hasCurrent
                    ? _coverImage(
                        key: ValueKey<Object>(
                          currentBytes != null
                              ? Object.hash(
                                  currentBytes.length,
                                  currentBytes.hashCode,
                                )
                              : currentUrl!,
                        ),
                        // Bytes first — durable across Windows minimize.
                        url: currentBytes == null ? currentUrl : null,
                        bytes: currentBytes,
                        size: size,
                        cacheW: decodeW,
                      )
                    : SizedBox.expand(
                        key: ValueKey(waiting ? 'blur-wait' : 'empty'),
                      ),
              ),
              if (!showBlur && !hasCurrent)
                Center(
                  child: Icon(
                    Icons.music_note_rounded,
                    color: Colors.white38,
                    size: noteSize,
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

  static String? _validUrl(String? raw) {
    final v = raw?.trim();
    if (v == null || v.isEmpty) return null;
    if (!v.startsWith('https://') && !v.startsWith('http://')) return null;
    return v;
  }

  static Widget _coverImage({
    Key? key,
    String? url,
    Uint8List? bytes,
    required double size,
    required int? cacheW,
  }) {
    if (bytes != null) {
      return Image.memory(
        bytes,
        key: key,
        fit: BoxFit.cover,
        width: size,
        height: size,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
        cacheWidth: cacheW,
      );
    }
    return Image.network(
      url!,
      key: key,
      fit: BoxFit.cover,
      width: size,
      height: size,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      cacheWidth: cacheW,
      errorBuilder: (context, error, stackTrace) => const SizedBox.expand(),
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
