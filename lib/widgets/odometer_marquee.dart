import 'package:material_ui/material_ui.dart';

import 'marquee_text.dart';

/// Single-line label with marquee when it overflows.
/// No cross-fade here — parents own track-change transitions so old/new
/// text never stack (that caused the ghost titles).
class OdometerMarquee extends StatelessWidget {
  const OdometerMarquee({
    super.key,
    required this.text,
    required this.style,
    this.height,
  });

  final String text;
  final TextStyle? style;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final resolvedHeight = height ?? ((style?.fontSize ?? 18) * 1.35);
    return SizedBox(
      height: resolvedHeight,
      width: double.infinity,
      child: ClipRect(
        child: MarqueeText(
          key: ValueKey(text),
          text: text,
          style: style,
          textAlign: TextAlign.start,
        ),
      ),
    );
  }
}
