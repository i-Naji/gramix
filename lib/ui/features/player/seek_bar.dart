import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/look.dart';

/// Seeks by tap and drag. [paint] and [builder] decide how it looks.
class SeekBar extends StatefulWidget {
  const SeekBar(
    this.audio, {
    super.key,
    required this.length,
    required this.height,
    required this.paint,
    required this.builder,
  });
  final Playback audio;
  final Duration length;
  final double height;
  final CustomPainter Function(double at, double loaded) paint;
  final Widget Function(Widget track, Widget at, Widget all) builder;
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  int get _max => widget.length.inMilliseconds;

  void _seek(double part) => unawaited(
    widget.audio.seek(Duration(milliseconds: (part * _max).round())),
  );

  Widget _time(String text) => ExcludeSemantics(
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        fontSize: 13,
        color: context.look.muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  /// Repaints alone, once per tick.
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: StreamBuilder<Duration>(
      stream: TickerMode.valuesOf(context).enabled
          ? widget.audio.positions
          : null,
      builder: (context, _) => ValueListenableBuilder(
        valueListenable: widget.audio.loaded,
        builder: (context, loaded, _) {
          final at = _max == 0
              ? 0.0
              : (_drag ?? widget.audio.position.inMilliseconds / _max).clamp(
                  0.0,
                  1.0,
                );
          final seconds = (at * _max) ~/ 1000, all = _max ~/ 1000;
          return widget.builder(
            _track(at, loaded.clamp(0.0, 1.0)),
            _time(clock(seconds)),
            _time(clock(all)),
          );
        },
      ),
    ),
  );

  Widget _track(double at, double loaded) {
    final step = _max == 0 ? 0.0 : 10000 / _max;
    String time(double part) => clock((part.clamp(0.0, 1.0) * _max) ~/ 1000);
    final all = time(1);
    return LayoutBuilder(
      builder: (context, size) {
        final width = size.maxWidth;
        double part(Offset at) => (at.dx / width).clamp(0.0, 1.0);
        return Semantics(
          slider: true,
          label: 'Position',
          value: '${time(at)} of $all',
          increasedValue: '${time(at + step)} of $all',
          decreasedValue: '${time(at - step)} of $all',
          onIncrease: _max == 0
              ? null
              : () => _seek((at + step).clamp(0.0, 1.0)),
          onDecrease: _max == 0
              ? null
              : () => _seek((at - step).clamp(0.0, 1.0)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // A double tap of a screen reader would land in the middle.
            excludeFromSemantics: true,
            onTapUp: _max == 0 ? null : (d) => _seek(part(d.localPosition)),
            onHorizontalDragUpdate: _max == 0
                ? null
                : (d) => setState(() => _drag = part(d.localPosition)),
            onHorizontalDragCancel: () => setState(() => _drag = null),
            onHorizontalDragEnd: (_) {
              final to = _drag;
              setState(() => _drag = null);
              if (to != null) _seek(to);
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CustomPaint(
                  size: Size(width, widget.height),
                  painter: widget.paint(at, loaded),
                ),
                if (_drag != null)
                  Positioned(
                    left: at * width,
                    top: -20,
                    child: FractionalTranslation(
                      translation: const Offset(-.5, 0),
                      child: _Bubble(time(at)),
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

class _Bubble extends StatelessWidget {
  const _Bubble(this.time);
  final String time;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: look.text,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text(
              time,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: look.paper,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LinePainter extends CustomPainter {
  const LinePainter(this.look, {required this.at, required this.loaded});
  final Look look;
  final double at, loaded;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    void line(double to, Color color) => canvas.drawLine(
      Offset(2, y),
      Offset(2 + (size.width - 4) * to, y),
      brush..color = color,
    );
    line(1, look.line);
    if (loaded > 0) line(loaded, look.muted.withValues(alpha: .45));
    if (at > 0) line(at, look.accent);
    canvas.drawCircle(
      Offset(2 + (size.width - 4) * at, y),
      6,
      Paint()..color = look.accent,
    );
  }

  @override
  bool shouldRepaint(LinePainter old) =>
      old.at != at || old.loaded != loaded || old.look != look;
}
