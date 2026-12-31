import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gramix/playback/mix.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/look.dart';

typedef Span = ({double start, double end});

/// The colour at [part] of the bar if two songs are mixed there.
Color? mixed(Look look, List<Span> spans, double part, {double near = 0}) {
  for (final (:start, :end) in spans) {
    if (part + near <= start || part - near >= end) continue;
    final (left, right) = look.mix;
    final along = end > start ? (part - start) / (end - start) : 0.0;
    return Color.lerp(left, right, along.clamp(0.0, 1.0));
  }
  return null;
}

/// Seeks by tap and drag. [paint] and [builder] decide how it looks. Of a
/// song that is mixed it shows only what is heard.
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
  final CustomPainter Function(double at, double loaded, List<Span> shared)
  paint;
  final Widget Function(Widget track, Widget at, Widget all) builder;
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  /// The bar does not change under the finger.
  Mix? _held;

  Mix? get _mix => _drag == null ? widget.audio.mix.value : _held;
  int get _from => _mix?.from.inMilliseconds ?? 0;
  int get _max => (_mix?.length ?? widget.length).inMilliseconds;

  void _seek(double part) => unawaited(
    widget.audio.seek(Duration(milliseconds: _from + (part * _max).round())),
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
      builder: (context, _) => ListenableBuilder(
        listenable: Listenable.merge([widget.audio.loaded, widget.audio.mix]),
        builder: (context, _) {
          final all = widget.length.inMilliseconds;
          final loaded = _max == 0
              ? 0.0
              : (widget.audio.loaded.value * all - _from) / _max;
          final at = _max == 0
              ? 0.0
              : (_drag ?? (widget.audio.position.inMilliseconds - _from) / _max)
                    .clamp(0.0, 1.0);
          final seconds = (at * _max) ~/ 1000;
          return widget.builder(
            _track(at, loaded.clamp(0.0, 1.0)),
            _time(clock(seconds)),
            _time(clock(_max ~/ 1000)),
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
                : (d) => setState(() {
                    if (_drag == null) _held = widget.audio.mix.value;
                    _drag = part(d.localPosition);
                  }),
            onHorizontalDragCancel: () => setState(() => _drag = null),
            onHorizontalDragEnd: (_) {
              if (_drag case final to?) _seek(to);
              setState(() => _drag = null);
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CustomPaint(
                  size: Size(width, widget.height),
                  painter: widget.paint(at, loaded, _mix?.shared ?? const []),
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
  const LinePainter(
    this.look, {
    required this.at,
    required this.loaded,
    this.shared = const [],
  });
  final Look look;
  final double at, loaded;
  final List<Span> shared;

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
    final (left, right) = look.mix;
    for (final (:start, :end) in shared) {
      // Also the shortest one can be seen.
      final long = max((size.width - 4) * (end - start), 6.0);
      final x = min(2 + (size.width - 4) * start, size.width - 2 - long);
      final box = Rect.fromLTWH(x, y - 2, long, 4);
      final here = at >= start;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + long, y),
        Paint()
          ..strokeWidth = here ? 5 : 4
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(colors: [left, right]).createShader(box),
      );
    }
    canvas.drawCircle(
      Offset(2 + (size.width - 4) * at, y),
      6,
      Paint()..color = mixed(look, shared, at) ?? look.accent,
    );
  }

  @override
  bool shouldRepaint(LinePainter old) =>
      old.at != at ||
      old.loaded != loaded ||
      old.look != look ||
      !listEquals(old.shared, shared);
}
