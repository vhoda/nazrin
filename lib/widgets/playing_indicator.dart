import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Equalizer bars for the playing queue row — capped at ~10 fps.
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

class _PlayingIndicatorState extends State<PlayingIndicator> {
  Timer? _tick;
  double _phase = 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      setState(() => _phase = (_phase + 0.12) % 1.0);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _bar(0.0),
          _bar(0.33),
          _bar(0.66),
        ],
      ),
    );
  }

  Widget _bar(double phase) {
    final t = (_phase + phase) % 1.0;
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
