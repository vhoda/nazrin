import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// How a camera-roll photo fills the 9:16 Stories background.
enum StoryBackgroundFit {
  /// Show the whole photo, with dark bars if needed.
  normal,

  /// Crop and zoom so the photo fills the story.
  enlarged,
}

/// Public data for a Stories card: only cover, title and artist.
class StoryCardData {
  const StoryCardData({
    required this.title,
    required this.artist,
    this.coverBytes,
    this.formatBadge,
  });

  final String title;
  final String artist;
  final Uint8List? coverBytes;

  /// Shown as a pill over the placeholder (modules / tracks without art).
  final String? formatBadge;
}

/// Renders the Apple Music–style Stories assets as PNG bytes:
/// a blurred 9:16 background and a white sticker card.
class StoryShareCard {
  StoryShareCard._();

  static const backgroundSize = Size(1080, 1920);
  static const _stickerWidth = 720.0;
  static const _pad = 40.0;
  static const _coverRadius = 30.0;
  static const _coverGap = 26.0;
  static const _brandGap = 18.0;
  static const _bottomPad = 24.0;
  static const _cardRadius = 36.0;
  static const _brandAsset = 'assets/brand/nazrin_icon.png';
  static const _titleColor = Color(0xFF111114);
  static const _artistColor = Color(0xFF6B6B72);
  static const _brandColor = Color(0xFF8E8E93);

  static Future<Uint8List> renderBackground(StoryCardData data) async {
    final full = Offset.zero & backgroundSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);
    canvas.drawRect(full, Paint()..color = AppTheme.missingCover);

    // Small decode: it gets blurred anyway.
    final cover = await _decode(data.coverBytes, targetWidth: 360);
    if (cover != null) {
      final dst = full.inflate(180);
      canvas.saveLayer(
        full,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 70,
            sigmaY: 70,
            tileMode: TileMode.clamp,
          ),
      );
      canvas.drawImageRect(
        cover,
        _centerCrop(cover, dst.size),
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
      canvas.drawRect(
        full,
        Paint()..color = Colors.black.withValues(alpha: 0.22),
      );
      cover.dispose();
    }

    return _encode(
      recorder,
      backgroundSize.width.toInt(),
      backgroundSize.height.toInt(),
    );
  }

  /// 9:16 background from a photo picked on the phone. Throws if it cannot decode.
  static Future<Uint8List> renderPhotoBackground(
    Uint8List photoBytes, {
    required StoryBackgroundFit fit,
  }) async {
    final photo = await _decode(photoBytes, targetWidth: 1440);
    if (photo == null) {
      throw StateError('story photo decode failed');
    }
    final full = Offset.zero & backgroundSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);
    canvas.drawRect(full, Paint()..color = AppTheme.missingCover);

    if (fit == StoryBackgroundFit.enlarged) {
      canvas.drawImageRect(
        photo,
        _centerCrop(photo, backgroundSize),
        full,
        Paint()..filterQuality = FilterQuality.high,
      );
    } else {
      final fitted = _containRect(photo, backgroundSize);
      canvas.drawImageRect(
        photo,
        Rect.fromLTWH(
          0,
          0,
          photo.width.toDouble(),
          photo.height.toDouble(),
        ),
        fitted,
        Paint()..filterQuality = FilterQuality.high,
      );
    }
    canvas.drawRect(
      full,
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    photo.dispose();

    return _encode(
      recorder,
      backgroundSize.width.toInt(),
      backgroundSize.height.toInt(),
    );
  }

  static Future<Uint8List> renderSticker(StoryCardData data) async {
    await _ensureFonts();
    const width = _stickerWidth;
    const coverSize = width - _pad * 2;

    final title = _paragraph(
      data.title,
      size: 44,
      weight: FontWeight.w800,
      color: _titleColor,
      maxLines: 2,
      width: coverSize,
    );
    final artistText = data.artist.trim();
    final artist = artistText.isEmpty
        ? null
        : _paragraph(
            artistText,
            size: 34,
            weight: FontWeight.w500,
            color: _artistColor,
            maxLines: 2,
            width: coverSize,
          );
    const brandIconSize = 40.0;
    final brand = _paragraph(
      'Nazrin',
      size: 28,
      weight: FontWeight.w600,
      color: _brandColor,
      maxLines: 1,
      width: coverSize - brandIconSize - 14,
    );
    final brandRowHeight = math.max(brandIconSize, brand.height);

    final height = _pad +
        coverSize +
        _coverGap +
        title.height +
        (artist == null ? 0 : 6 + artist.height) +
        _brandGap +
        brandRowHeight +
        _bottomPad;

    final bounds = Rect.fromLTWH(0, 0, width, height.ceilToDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, bounds);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(_cardRadius)),
      Paint()..color = Colors.white,
    );

    final coverRect = Rect.fromLTWH(_pad, _pad, coverSize, coverSize);
    await _paintCover(canvas, coverRect, data);

    var y = coverRect.bottom + _coverGap;
    canvas.drawParagraph(title, Offset(_pad, y));
    y += title.height;
    if (artist != null) {
      y += 6;
      canvas.drawParagraph(artist, Offset(_pad, y));
      y += artist.height;
    }
    y += _brandGap;

    final icon = await _loadBrandIcon(brandIconSize);
    final iconRect = Rect.fromLTWH(
      _pad,
      y + (brandRowHeight - brandIconSize) / 2,
      brandIconSize,
      brandIconSize,
    );
    if (icon != null) {
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(iconRect, const Radius.circular(10)),
      );
      canvas.drawImageRect(
        icon,
        Rect.fromLTWH(0, 0, icon.width.toDouble(), icon.height.toDouble()),
        iconRect,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
      icon.dispose();
    }
    canvas.drawParagraph(
      brand,
      Offset(
        iconRect.right + 14,
        y + (brandRowHeight - brand.height) / 2,
      ),
    );

    return _encode(recorder, width.toInt(), bounds.height.toInt());
  }

  static Future<void> _paintCover(
    Canvas canvas,
    Rect rect,
    StoryCardData data,
  ) async {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(_coverRadius),
    );
    final cover = await _decode(data.coverBytes, targetWidth: 1024);

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(rect, Paint()..color = AppTheme.missingCover);
    if (cover != null) {
      canvas.drawImageRect(
        cover,
        _centerCrop(cover, rect.size),
        rect,
        Paint()..filterQuality = FilterQuality.high,
      );
      cover.dispose();
    } else {
      _paintNote(canvas, rect);
    }
    canvas.restore();

    final badge = _normalizeBadge(data.formatBadge);
    if (badge.isNotEmpty) _paintPill(canvas, rect, badge);
  }

  static void _paintNote(Canvas canvas, Rect rect) {
    const icon = Icons.music_note_rounded;
    final family = icon.fontPackage == null
        ? icon.fontFamily
        : 'packages/${icon.fontPackage}/${icon.fontFamily}';
    final size = rect.width * 0.28;
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(fontFamily: family, fontSize: size, height: 1),
    )
      ..pushStyle(
        ui.TextStyle(color: Colors.white38, fontFamily: family, fontSize: size),
      )
      ..addText(String.fromCharCode(icon.codePoint));
    final note = builder.build()
      ..layout(ui.ParagraphConstraints(width: rect.width));
    canvas.drawParagraph(
      note,
      Offset(
        rect.center.dx - note.maxIntrinsicWidth / 2,
        rect.center.dy - note.height / 2,
      ),
    );
  }

  /// Same look as the `_FormatPill` in `cover_placeholder.dart`, scaled up.
  static void _paintPill(Canvas canvas, Rect cover, String label) {
    final text = _paragraph(
      label,
      size: 30,
      weight: FontWeight.w700,
      color: AppTheme.playerPrimarySoft,
      maxLines: 1,
      width: cover.width / 2,
      height: 1,
    );
    const hPad = 18.0;
    const vPad = 10.0;
    const inset = 22.0;
    final pillW = text.maxIntrinsicWidth + hPad * 2;
    final pillH = text.height + vPad * 2;
    final pill = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        cover.right - inset - pillW,
        cover.bottom - inset - pillH,
        pillW,
        pillH,
      ),
      Radius.circular(pillH / 2),
    );
    canvas.drawRRect(
      pill,
      Paint()..color = Colors.black.withValues(alpha: 0.72),
    );
    canvas.drawRRect(
      pill,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppTheme.playerPrimarySoft.withValues(alpha: 0.55),
    );
    canvas.drawParagraph(
      text,
      Offset(pill.left + hPad, pill.top + vPad),
    );
  }

  static ui.Paragraph _paragraph(
    String text, {
    required double size,
    required FontWeight weight,
    required Color color,
    required int maxLines,
    required double width,
    double height = 1.15,
  }) {
    final family = GoogleFonts.outfit(fontWeight: weight).fontFamily;
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        maxLines: maxLines,
        ellipsis: '…',
        fontFamily: family,
        fontSize: size,
        fontWeight: weight,
        height: height,
      ),
    )
      ..pushStyle(
        ui.TextStyle(
          color: color,
          fontFamily: family,
          fontSize: size,
          fontWeight: weight,
          height: height,
        ),
      )
      ..addText(text);
    return builder.build()..layout(ui.ParagraphConstraints(width: width));
  }

  static Future<void> _ensureFonts() async {
    try {
      await GoogleFonts.pendingFonts([
        GoogleFonts.outfit(fontWeight: FontWeight.w500),
        GoogleFonts.outfit(fontWeight: FontWeight.w600),
        GoogleFonts.outfit(fontWeight: FontWeight.w700),
        GoogleFonts.outfit(fontWeight: FontWeight.w800),
      ]).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Falls back to the system font.
    }
  }

  static Future<ui.Image?> _loadBrandIcon(double size) async {
    try {
      final data = await rootBundle.load(_brandAsset);
      return await _decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: (size * 2).round(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image?> _decode(Uint8List? bytes, {int? targetWidth}) async {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Rect _centerCrop(ui.Image image, Size target) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    final scale = math.max(target.width / iw, target.height / ih);
    final sw = target.width / scale;
    final sh = target.height / scale;
    return Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh);
  }

  static Rect _containRect(ui.Image image, Size target) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    final scale = math.min(target.width / iw, target.height / ih);
    final dw = iw * scale;
    final dh = ih * scale;
    return Rect.fromLTWH(
      (target.width - dw) / 2,
      (target.height - dh) / 2,
      dw,
      dh,
    );
  }

  static Future<Uint8List> _encode(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG encode failed');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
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
