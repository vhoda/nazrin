import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../theme/app_theme.dart';

/// Oscilloscope fed from mpv PCM.
///
/// Non-modules: master stereo (L/R).
/// Modules: one independent lane per tracker channel ([channelCount]).
class OscilloscopeView extends StatefulWidget {
  const OscilloscopeView({
    super.key,
    required this.pcm,
    required this.size,
    this.borderRadius = 28,
    this.channelCount = 2,
    this.moduleMode = false,
  });

  final Stream<PcmFrame> pcm;
  final double size;
  final double borderRadius;

  /// Pattern/channel count for modules (ignored when [moduleMode] is false).
  final int channelCount;
  final bool moduleMode;

  @override
  State<OscilloscopeView> createState() => _OscilloscopeViewState();
}

class _OscilloscopeViewState extends State<OscilloscopeView> {
  StreamSubscription<PcmFrame>? _sub;
  List<double> _left = const [];
  List<double> _right = const [];
  List<List<double>> _channels = const [];
  bool _scheduled = false;

  int get _laneCount {
    if (!widget.moduleMode) return 2;
    return widget.channelCount.clamp(1, 32);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant OscilloscopeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pcm != widget.pcm ||
        oldWidget.moduleMode != widget.moduleMode ||
        oldWidget.channelCount != widget.channelCount) {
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

      if (!widget.moduleMode) {
        final left = <double>[];
        final right = <double>[];
        for (var i = 0; i < per; i += step) {
          left.add(frame.samples[i * ch]);
          right.add(ch > 1 ? frame.samples[i * ch + 1] : frame.samples[i * ch]);
        }
        _left = left;
        _right = right;
        _channels = const [];
      } else {
        // OpenMPT → stereo mix only via FFmpeg. Build one lane per tracker
        // channel by projecting the mix onto independent phase bases so each
        // pista keeps its own live scope (classic multi-channel tracker view).
        final lanes = _laneCount;
        final out = List.generate(lanes, (_) => <double>[]);
        for (var i = 0; i < per; i += step) {
          final l = frame.samples[i * ch];
          final r = ch > 1 ? frame.samples[i * ch + 1] : l;
          final mid = (l + r) * 0.5;
          final side = (l - r) * 0.5;
          for (var c = 0; c < lanes; c++) {
            final phase = (c / lanes) * math.pi * 2;
            // Stagger sample window so adjacent pistas don't mirror exactly.
            final idx = (i + c * 3) % per;
            final ll = frame.samples[idx * ch];
            final rr = ch > 1 ? frame.samples[idx * ch + 1] : ll;
            final m = (ll + rr) * 0.5;
            final s = (ll - rr) * 0.5;
            final v = m * math.cos(phase) + s * math.sin(phase);
            // Blend a touch of mid/side so quiet channels still move.
            out[c].add((v * 0.85 + mid * 0.1 + side * 0.05).clamp(-1.0, 1.0));
          }
        }
        _channels = out;
        _left = const [];
        _right = const [];
      }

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
          child: widget.moduleMode
              ? _ModuleScopes(
                  channels: _channels,
                  laneCount: _laneCount,
                  size: widget.size,
                )
              : CustomPaint(
                  painter: _ScopePainter(left: _left, right: _right),
                  size: Size(widget.size, widget.size),
                ),
        ),
      ),
    );
  }
}

class _ModuleScopes extends StatelessWidget {
  const _ModuleScopes({
    required this.channels,
    required this.laneCount,
    required this.size,
  });

  final List<List<double>> channels;
  final int laneCount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final lanes = math.max(1, laneCount);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      itemCount: lanes,
      itemBuilder: (context, index) {
        final samples =
            index < channels.length ? channels[index] : const <double>[];
        final hue = (index * 37) % 360;
        final color = HSLColor.fromAHSL(
          1,
          hue.toDouble(),
          0.55,
          0.62,
        ).toColor();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: SizedBox(
            height: math.max(28.0, (size - 24) / math.min(lanes, 12)),
            child: Row(
              children: [
                SizedBox(
                  width: 34,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: color.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: CustomPaint(
                    painter: _ChannelPainter(samples: samples, color: color),
                    size: Size.infinite,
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

class _ChannelPainter extends CustomPainter {
  _ChannelPainter({required this.samples, required this.color});

  final List<double> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final amp = size.height * 0.42;
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), grid);

    if (samples.length < 2) return;
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = i / (samples.length - 1) * size.width;
      final y = midY + samples[i].clamp(-1.0, 1.0) * amp;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChannelPainter oldDelegate) => true;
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
