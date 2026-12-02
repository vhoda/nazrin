import 'package:material_ui/material_ui.dart';

/// Horizontal scrolling band for long single-line titles.
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.textAlign = TextAlign.start,
    this.velocity = 28,
    this.gap = 40,
    this.pause = const Duration(milliseconds: 900),
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final double velocity;
  final double gap;
  final Duration pause;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _textWidth = 0;
  double _viewport = 0;
  bool _needsScroll = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _controller.stop();
      _controller.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndRun());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _measureAndRun() {
    if (!mounted) return;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _textWidth = painter.width;
    _needsScroll = _textWidth > _viewport + 1;
    if (!_needsScroll) {
      _controller.stop();
      _controller.value = 0;
      setState(() {});
      return;
    }
    final travel = _textWidth + widget.gap;
    final seconds = (travel / widget.velocity).clamp(4.0, 28.0);
    _controller.duration = Duration(milliseconds: (seconds * 1000).round());
    _runLoop();
  }

  Future<void> _runLoop() async {
    while (mounted && _needsScroll) {
      await Future<void>.delayed(widget.pause);
      if (!mounted || !_needsScroll) return;
      await _controller.forward(from: 0);
      if (!mounted || !_needsScroll) return;
      _controller.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if ((width - _viewport).abs() > 0.5) {
          _viewport = width;
          WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndRun());
        }

        if (!_needsScroll) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.textAlign,
            style: widget.style,
          );
        }

        final offset = _controller.value * (_textWidth + widget.gap);
        return ClipRect(
          child: SizedBox(
            height: (widget.style?.fontSize ?? 16) * 1.35,
            width: width,
            child: Stack(
              children: [
                Transform.translate(
                  offset: Offset(-offset, 0),
                  child: Text(
                    widget.text,
                    maxLines: 1,
                    softWrap: false,
                    style: widget.style,
                  ),
                ),
                Transform.translate(
                  offset: Offset(-offset + _textWidth + widget.gap, 0),
                  child: Text(
                    widget.text,
                    maxLines: 1,
                    softWrap: false,
                    style: widget.style,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
