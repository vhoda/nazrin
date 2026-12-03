import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../theme/app_theme.dart';

/// Master stereo oscilloscope fed from mpv PCM (mixed output).
class OscilloscopeView extends StatefulWidget {
  const OscilloscopeView({
    super.key,
    required this.pcm,
    required this.size,
    this.borderRadius = 28,
  });

  final Stream<PcmFrame> pcm;
  final double size;
  final double borderRadius;

  @override
  State<OscilloscopeView> createState() => _OscilloscopeViewState();
}

class _OscilloscopeViewState extends State<OscilloscopeView> {
  StreamSubscription<PcmFrame>? _sub;
  List<double> _left = const [];
  List<double> _right = const [];
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant OscilloscopeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pcm != widget.pcm) {
      _sub?.cancel();
      _listen();
    }
  }

  void _listen() {
    _sub = widget.pcm.listen((frame) {
      final ch = math.max(1, frame.channels);
      final per = frame.samplesPerChannel;
      if (per <= 0) return;
      final step = math.max(1, per ~/ 160);
      final left = <double>[];
      final right = <double>[];
      for (var i = 0; i < per; i += step) {
        left.add(frame.samples[i * ch]);
        right.add(ch > 1 ? frame.samples[i * ch + 1] : frame.samples[i * ch]);
      }
      _left = left;
      _right = right;
      if (_scheduled) return;
      _scheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (mounted) setState(() {});
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: ColoredBox(
        color: AppTheme.missingCover,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _ScopePainter(left: _left, right: _right),
            size: Size(widget.size, widget.size),
          ),
        ),
      ),
    );
  }
}

class _ScopePainter extends CustomPainter {
  _ScopePainter({required this.left, required this.right});

  final List<double> left;
  final List<double> right;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final amp = size.height * 0.38;
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), grid);

    void drawWave(List<double> samples, Color color, double yOffset) {
      if (samples.length < 2) return;
      final path = Path();
      for (var i = 0; i < samples.length; i++) {
        final x = i / (samples.length - 1) * size.width;
        final y = midY + yOffset + samples[i].clamp(-1.0, 1.0) * amp * 0.45;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      canvas.drawPath(path, paint);
    }

    drawWave(left, AppTheme.playerPrimarySoft, -size.height * 0.12);
    drawWave(right, AppTheme.playerPrimary, size.height * 0.12);
  }

  @override
  bool shouldRepaint(covariant _ScopePainter oldDelegate) => true;
}
