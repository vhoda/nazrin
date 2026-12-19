import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../services/openmpt/openmpt_player.dart';
import '../theme/app_theme.dart';

/// Oscilloscope fed from mpv PCM and/or OpenMPT channel scopes.
/// Hard-capped at **10 fps** to keep GPU/CPU low on long sessions.
class OscilloscopeView extends StatefulWidget {
  const OscilloscopeView({
    super.key,
    required this.pcm,
    required this.size,
    this.borderRadius = 28,
    this.channelCount = 2,
    this.moduleMode = false,
    this.moduleScopes,
    this.latestScopes,
    this.mutedChannels,
    this.onToggleMute,
  });

  final Stream<PcmFrame> pcm;
  final double size;
  final double borderRadius;
  final int channelCount;
  final bool moduleMode;
  final Stream<ModuleChannelScopes>? moduleScopes;
  final ModuleChannelScopes? latestScopes;
  final List<bool>? mutedChannels;
  final ValueChanged<int>? onToggleMute;

  @override
  State<OscilloscopeView> createState() => _OscilloscopeViewState();
}

class _OscilloscopeViewState extends State<OscilloscopeView>
    with SingleTickerProviderStateMixin {
  static const _paintInterval = Duration(milliseconds: 100); // 10 fps
  static const _maxPoints = 64;

  StreamSubscription<PcmFrame>? _pcmSub;
  StreamSubscription<ModuleChannelScopes>? _scopeSub;
  Ticker? _ticker;
  List<double> _left = const [];
  List<double> _right = const [];
  List<Float32List> _waves = const [];
  List<bool> _muted = const [];
  List<double> _vu = const [];
  bool _dirty = false;
  int _paintGen = 0;

  int get _laneCount {
    if (!widget.moduleMode) return 2;
    return widget.channelCount.clamp(1, 32);
  }

  @override
  void initState() {
    super.initState();
    _muted = List<bool>.from(
      widget.mutedChannels ?? List<bool>.filled(_laneCount, false),
    );
    _listen();
  }

  @override
  void didUpdateWidget(covariant OscilloscopeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pcm != widget.pcm ||
        oldWidget.moduleScopes != widget.moduleScopes ||
        oldWidget.moduleMode != widget.moduleMode ||
        oldWidget.channelCount != widget.channelCount) {
      _pcmSub?.cancel();
      _scopeSub?.cancel();
      _ticker?.dispose();
      _ticker = null;
      _listen();
    } else if (widget.latestScopes != null &&
        widget.latestScopes != oldWidget.latestScopes) {
      _applySnap(widget.latestScopes!);
    }
  }

  void _listen() {
    var lastPaint = Duration.zero;
    _ticker = createTicker((elapsed) {
      if (!_dirty || !mounted) return;
      if (elapsed - lastPaint < _paintInterval) return;
      lastPaint = elapsed;
      _dirty = false;
      _paintGen++;
      setState(() {});
    })
      ..start();

    if (widget.moduleMode && widget.moduleScopes != null) {
      final seed = widget.latestScopes;
      if (seed != null) {
        _applySnap(seed);
      } else if (_waves.isEmpty) {
        _waves = List.generate(_laneCount, (_) => Float32List(_maxPoints));
        _vu = List<double>.filled(_laneCount, 0);
      }
      _scopeSub = widget.moduleScopes!.listen((snap) {
        if (!mounted) return;
        _applySnap(snap);
      });
      return;
    }

    _pcmSub = widget.pcm.listen(_ingestStereo);
  }

  void _applySnap(ModuleChannelScopes snap) {
    _waves = snap.waves;
    _muted = snap.muted;
    _vu = snap.vu;
    _dirty = true;
  }

  void _ingestStereo(PcmFrame frame) {
    final ch = math.max(1, frame.channels);
    final per = frame.samplesPerChannel;
    if (per <= 0) return;
    final step = math.max(1, per ~/ _maxPoints);
    final left = List<double>.filled(_maxPoints, 0, growable: false);
    final right = List<double>.filled(_maxPoints, 0, growable: false);
    var o = 0;
    for (var i = 0; i < per && o < _maxPoints; i += step, o++) {
      left[o] = frame.samples[i * ch];
      right[o] = ch > 1 ? frame.samples[i * ch + 1] : frame.samples[i * ch];
    }
    _left = left;
    _right = right;
    _dirty = true;
  }

  @override
  void dispose() {
    _pcmSub?.cancel();
    _scopeSub?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: ColoredBox(
          color: const Color(0xFF0E0E10),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: widget.moduleMode
                ? _ModuleChannelGrid(
                    laneCount: _laneCount,
                    waves: _waves,
                    muted: _muted,
                    vu: _vu,
                    paintGen: _paintGen,
                    onToggleMute: widget.onToggleMute,
                  )
                : CustomPaint(
                    painter: _ScopePainter(
                      left: _left,
                      right: _right,
                      paintGen: _paintGen,
                    ),
                    size: Size(widget.size, widget.size),
                  ),
          ),
        ),
      ),
    );
  }
}

class _ModuleChannelGrid extends StatelessWidget {
  const _ModuleChannelGrid({
    required this.laneCount,
    required this.waves,
    required this.muted,
    required this.vu,
    required this.paintGen,
    required this.onToggleMute,
  });

  final int laneCount;
  final List<Float32List> waves;
  final List<bool> muted;
  final List<double> vu;
  final int paintGen;
  final ValueChanged<int>? onToggleMute;

  @override
  Widget build(BuildContext context) {
    final lanes = math.max(1, laneCount);
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = 8.0;
        const gap = 6.0;
        final cols = lanes <= 4
            ? 2
            : lanes <= 9
                ? 3
                : 4;
        final rows = (lanes / cols).ceil();
        final cellW =
            (constraints.maxWidth - pad * 2 - gap * (cols - 1)) / cols;
        final cellH =
            (constraints.maxHeight - pad * 2 - gap * (rows - 1)) / rows;

        return Padding(
          padding: const EdgeInsets.all(pad),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = 0; i < lanes; i++)
                SizedBox(
                  width: cellW,
                  height: cellH,
                  child: _ChannelPad(
                    index: i,
                    samples: i < waves.length ? waves[i] : null,
                    muted: i < muted.length ? muted[i] : false,
                    vu: i < vu.length ? vu[i] : 0,
                    paintGen: paintGen,
                    onTap: onToggleMute == null ? null : () => onToggleMute!(i),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ChannelPad extends StatelessWidget {
  const _ChannelPad({
    required this.index,
    required this.samples,
    required this.muted,
    required this.vu,
    required this.paintGen,
    required this.onTap,
  });

  final int index;
  final Float32List? samples;
  final bool muted;
  final double vu;
  final int paintGen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Ink(
          decoration: BoxDecoration(
            color: muted ? const Color(0xFF3A1010) : const Color(0xFF161618),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: muted
                  ? const Color(0xFFAA3030)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 5,
                top: 3,
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (muted)
                const Center(
                  child: Text(
                    'MUTE',
                    style: TextStyle(
                      color: Color(0xFFFF5555),
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      letterSpacing: 1.2,
                    ),
                  ),
                )
              else ...[
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                    child: CustomPaint(
                      painter: _ChannelPainter(
                        samples: samples ?? Float32List(0),
                        color: const Color(0xFF5CFF6A),
                        paintGen: paintGen,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: 3,
                  height: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: vu.clamp(0.0, 1.0),
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      color: const Color(0xFF5CFF6A).withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelPainter extends CustomPainter {
  _ChannelPainter({
    required this.samples,
    required this.color,
    required this.paintGen,
  });

  final Float32List samples;
  final Color color;
  final int paintGen;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final amp = size.height * 0.42;
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1
      ..isAntiAlias = false;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), grid);

    if (samples.length < 2) return;
    final path = Path();
    final last = samples.length - 1;
    for (var i = 0; i < samples.length; i++) {
      final x = i / last * size.width;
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
      ..strokeWidth = 1.1
      ..isAntiAlias = false;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChannelPainter oldDelegate) =>
      oldDelegate.paintGen != paintGen;
}

class _ScopePainter extends CustomPainter {
  _ScopePainter({
    required this.left,
    required this.right,
    required this.paintGen,
  });

  final List<double> left;
  final List<double> right;
  final int paintGen;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final amp = size.height * 0.38;
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1
      ..isAntiAlias = false;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), grid);

    void drawWave(List<double> samples, Color color, double yOffset) {
      if (samples.length < 2) return;
      final path = Path();
      final last = samples.length - 1;
      for (var i = 0; i < samples.length; i++) {
        final x = i / last * size.width;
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
        ..strokeWidth = 1.4
        ..isAntiAlias = false;
      canvas.drawPath(path, paint);
    }

    drawWave(left, AppTheme.playerPrimarySoft, -size.height * 0.12);
    drawWave(right, AppTheme.playerPrimary, size.height * 0.12);
  }

  @override
  bool shouldRepaint(covariant _ScopePainter oldDelegate) =>
      oldDelegate.paintGen != paintGen;
}
