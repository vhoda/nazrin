import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Animated equalizer bars for the currently playing queue row.
class PlayingIndicator extends StatefulWidget {
  const PlayingIndicator({
    super.key,
    this.color = AppTheme.playerPrimarySoft,
    this.size = 22,
  });

  final Color color;
  final double size;

  @override
  State<PlayingIndicator> createState() => _PlayingIndicatorState();
}

class _PlayingIndicatorState extends State<PlayingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(0.0),
              _bar(0.33),
              _bar(0.66),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(double phase) {
    final t = (_controller.value + phase) % 1.0;
    final wave = (1 - (2 * (t - 0.5)).abs());
    final height = widget.size * (0.28 + 0.72 * wave);
    return Container(
      width: widget.size * 0.18,
      height: height,
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
