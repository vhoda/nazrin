import 'package:material_ui/material_ui.dart';

import 'marquee_text.dart';

/// Single-line odometer + marquee (title / artist / album). Never wraps.
class OdometerMarquee extends StatelessWidget {
  const OdometerMarquee({
    super.key,
    required this.text,
    required this.style,
    this.height,
    this.textAlign = TextAlign.start,
    this.duration = const Duration(milliseconds: 520),
  });

  final String text;
  final TextStyle? style;
  final double? height;
  final TextAlign textAlign;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final lineHeight = height ??
        ((style?.fontSize ?? 18) * (style?.height ?? 1.25)).clamp(18.0, 40.0);
    final align = switch (textAlign) {
      TextAlign.left || TextAlign.start => Alignment.centerLeft,
      TextAlign.right || TextAlign.end => Alignment.centerRight,
      _ => Alignment.center,
    };

    return SizedBox(
      height: lineHeight,
      width: double.infinity,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              alignment: align,
              clipBehavior: Clip.hardEdge,
              children: <Widget>[
                ...previousChildren,
                ?currentChild,
              ],
            );
          },
          transitionBuilder: (child, animation) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeInOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final isIncoming = child.key == ValueKey<String>(text);
            final begin =
                isIncoming ? const Offset(0, 0.55) : const Offset(0, -0.55);
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: begin,
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
          child: SizedBox(
            key: ValueKey<String>(text),
            height: lineHeight,
            width: double.infinity,
            child: MarqueeText(
              text: text,
              style: style,
              textAlign: textAlign,
            ),
          ),
        ),
      ),
    );
  }
}
