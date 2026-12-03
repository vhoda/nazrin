import 'package:material_ui/material_ui.dart';

import 'marquee_text.dart';

/// Fade/slide on text change, then marquee if the label overflows.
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
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            // Only keep the incoming child — previous marquees caused ghosts.
            return currentChild ?? const SizedBox.shrink();
          },
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.28),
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
