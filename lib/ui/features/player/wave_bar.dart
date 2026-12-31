import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/player/seek_bar.dart';

/// A made-up wave for a song, as Telegram has none. Always the same one.
List<double> waveOf(String song, {int bars = 58}) {
  var seed = 17;
  for (final unit in song.codeUnits) {
    seed = (seed * 31 + unit) & 0x3fffffff;
  }
  final random = Random(seed);
  final slow = random.nextDouble() * 6, fast = random.nextDouble() * 6;
  return [
    for (var i = 0; i < bars; i++)
      (.34 +
              .24 * sin(i / 4.6 + slow) +
              .16 * sin(i / 1.7 + fast) +
              .3 * random.nextDouble())
          .clamp(.14, 1.0),
  ];
}

class WaveBar extends StatefulWidget {
  const WaveBar(
    this.audio, {
    super.key,
    required this.song,
    required this.length,
    this.middle,
  });
  final Playback audio;
  final String song;
  final Duration length;

  final Widget? middle;
  @override
  State<WaveBar> createState() => _WaveBarState();
}

class _WaveBarState extends State<WaveBar> {
  late List<double> _wave = waveOf(widget.song);

  @override
  void didUpdateWidget(WaveBar old) {
    super.didUpdateWidget(old);
    if (old.song != widget.song) _wave = waveOf(widget.song);
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return SeekBar(
      widget.audio,
      key: ValueKey(widget.song),
      length: widget.length,
      height: 48,
      paint: (at, loaded, shared) =>
          _Wave(_wave, look, at: at, loaded: loaded, shared: shared),
      builder: (track, at, all) => Column(
        children: [
          track,
          if (hasLargeText(context) && widget.middle != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [at, all],
            ),
            widget.middle!,
          ] else
            Row(
              children: [
                Expanded(child: at),
                ?widget.middle,
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: all),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Wave extends CustomPainter {
  const _Wave(
    this.wave,
    this.look, {
    required this.at,
    required this.loaded,
    required this.shared,
  });
  final List<double> wave;
  final Look look;
  final double at, loaded;
  final List<Span> shared;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / wave.length;
    final brush = Paint()..strokeCap = StrokeCap.round;
    brush.strokeWidth = min(3.4, step * .55);
    for (final (i, height) in wave.indexed) {
      final part = (i + .5) / wave.length;
      final magic = mixed(look, shared, part, near: .5 / wave.length);
      brush.color = part <= at
          ? magic ?? look.accent
          : magic?.withValues(alpha: .8) ??
                (part <= loaded ? look.loaded : look.unplayed);
      final x = (i + .5) * step, half = height * 15;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) =>
      old.at != at ||
      old.loaded != loaded ||
      old.wave != wave ||
      old.look != look ||
      !listEquals(old.shared, shared);
}

class ProgressLine extends StatelessWidget {
  const ProgressLine(this.audio, this.length, {super.key, this.height = 3});
  final Playback audio;
  final Duration length;
  final double height;

  double _part(Duration at) {
    final mix = audio.mix.value;
    final all = mix?.length ?? length, from = mix?.from ?? Duration.zero;
    if (all <= Duration.zero) return 0;
    return ((at - from).inMilliseconds / all.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: StreamBuilder<Duration>(
        stream: audio.positions,
        initialData: audio.position,
        builder: (context, snapshot) => LinearProgressIndicator(
          value: _part(snapshot.data!),
          minHeight: height,
          borderRadius: BorderRadius.circular(height),
          color: context.look.accent,
          backgroundColor: context.look.line,
        ),
      ),
    ),
  );
}
