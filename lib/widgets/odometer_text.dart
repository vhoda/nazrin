import 'package:material_ui/material_ui.dart';

/// Vertical odometer-style text transition (title / artist / album).
class OdometerText extends StatelessWidget {
  const OdometerText({
    super.key,
    required this.text,
    required this.style,
    this.textAlign = TextAlign.center,
    this.maxLines = 2,
    this.duration = const Duration(milliseconds: 520),
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final int maxLines;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final align = switch (textAlign) {
      TextAlign.left || TextAlign.start => Alignment.centerLeft,
      TextAlign.right || TextAlign.end => Alignment.centerRight,
      _ => Alignment.center,
    };

    return ClipRect(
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
              if (currentChild != null) currentChild,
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
        child: Text(
          text,
          key: ValueKey<String>(text),
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );
  }
}
