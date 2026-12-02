import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Seamless horizontal marquee for long single-line labels.
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.textAlign = TextAlign.start,
    this.velocity = 34,
    this.gap = 48,
    this.pause = const Duration(milliseconds: 1200),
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
  late final AnimationController _controller = AnimationController(vsync: this);
  double _textWidth = 0;
  double _viewport = 0;
  bool _needsScroll = false;
  int _loopGen = 0;

  @override
  void dispose() {
    _loopGen++;
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _restart();
    }
  }

  void _restart() {
    _loopGen++;
    _controller.stop();
    _controller.value = 0;
    _needsScroll = false;
    _textWidth = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndRun());
  }

  void _measureAndRun() {
    if (!mounted || _viewport <= 0) return;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: null,
    )..layout();
    _textWidth = painter.width;
    final shouldScroll = _textWidth > _viewport + 2;
    if (!shouldScroll) {
      _needsScroll = false;
      _controller.stop();
      _controller.value = 0;
      if (mounted) setState(() {});
      return;
    }
    _needsScroll = true;
    final travel = _textWidth + widget.gap;
    final seconds = (travel / widget.velocity).clamp(3.5, 24.0);
    _controller.duration = Duration(milliseconds: (seconds * 1000).round());
    if (mounted) setState(() {});
    unawaited(_runLoop());
  }

  Future<void> _runLoop() async {
    final gen = ++_loopGen;
    while (mounted && _needsScroll && gen == _loopGen) {
      await Future<void>.delayed(widget.pause);
      if (!mounted || !_needsScroll || gen != _loopGen) return;
      try {
        await _controller.forward(from: 0);
      } catch (_) {
        return;
      }
      if (!mounted || !_needsScroll || gen != _loopGen) return;
      _controller.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lineHeight = (widget.style?.fontSize ?? 16) *
        (widget.style?.height ?? 1.25);

    return SizedBox(
      height: lineHeight,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (width <= 0) return const SizedBox.shrink();
          if ((width - _viewport).abs() > 0.5) {
            _viewport = width;
            WidgetsBinding.instance
                .addPostFrameCallback((_) => _measureAndRun());
          }

          if (!_needsScroll) {
            return Align(
              alignment: switch (widget.textAlign) {
                TextAlign.center => Alignment.center,
                TextAlign.right || TextAlign.end => Alignment.centerRight,
                _ => Alignment.centerLeft,
              },
              child: Text(
                widget.text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                textAlign: widget.textAlign,
                style: widget.style,
              ),
            );
          }

          return AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final offset = _controller.value * (_textWidth + widget.gap);
              return ClipRect(
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      left: -offset,
                      top: 0,
                      child: Text(
                        widget.text,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: widget.style,
                      ),
                    ),
                    Positioned(
                      left: -offset + _textWidth + widget.gap,
                      top: 0,
                      child: Text(
                        widget.text,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: widget.style,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
