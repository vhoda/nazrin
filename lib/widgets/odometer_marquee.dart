import 'package:material_ui/material_ui.dart';

import 'marquee_text.dart';

/// Odometer transition wrapping a horizontal marquee for long labels.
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
    final resolvedHeight = height ?? ((style?.fontSize ?? 18) * 1.4);
    return SizedBox(
      height: resolvedHeight,
      width: double.infinity,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                ...previousChildren,
                ?currentChild,
              ],
            );
          },
          transitionBuilder: (child, animation) {
            final isIncoming = child.key == ValueKey(text);
            final begin = isIncoming
                ? const Offset(0, 0.85)
                : const Offset(0, -0.85);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: begin,
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: MarqueeText(
            key: ValueKey(text),
            text: text,
            style: style,
            textAlign: TextAlign.start,
          ),
        ),
      ),
    );
  }
}
