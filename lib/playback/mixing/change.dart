import 'dart:math';

import 'package:gramix/playback/mixing/deck_bus.dart';

enum ChangeKind {
  /// The beats of both songs run together.
  blend,

  /// The new song starts on the beat where the old one stops.
  cut,

  /// The old song leaves with its last bars.
  exit,

  /// One gets softer while the other gets louder.
  fade,

  /// The new song follows without a gap.
  join,
}

/// How one song goes over into the next. [end] is where the first one is
/// gone, [start] is where the second one begins, both in their own seconds.
class Change {
  const Change(
    this.kind, {
    required this.end,
    this.start = 0,
    this.length = 0,
    this.bar = 2,
    this.ra = 1,
    this.rb = 1,
    this.swap = 0,
    this.drop = false,
  });

  /// A plain fade at the end of a song of [seconds].
  const Change.fade(double seconds, {this.start = 0, this.length = 6})
    : kind = ChangeKind.fade,
      end = seconds - 0.3,
      bar = 2,
      ra = 1,
      rb = 1,
      swap = 0,
      drop = false;

  const Change.join(double seconds, {this.start = 0})
    : kind = ChangeKind.join,
      end = seconds,
      length = 0,
      bar = 2,
      ra = 1,
      rb = 1,
      swap = 0,
      drop = false;

  final ChangeKind kind;
  final double end, start, length;

  /// The length of a bar, and the speeds of both songs while they are mixed.
  final double bar, ra, rb;

  /// The bar on which the bass changes hands.
  final double swap;

  /// The new song only really begins where the change ends.
  final bool drop;

  bool get blend => kind == ChangeKind.blend;

  /// Whether both songs have to be at an exact place.
  bool get strict => kind != ChangeKind.fade && kind != ChangeKind.join;

  /// How far both songs have to be here before it can begin.
  double get needA => end + 0.5;
  double get needB => into + 3;
  double get beat => bar / 4;

  /// How long the first song takes to reach the shared speed.
  double get ease => blend && (ra - 1).abs() > 1e-4 ? 4 * bar : 0;

  /// Where the first song is when the change begins.
  double get from =>
      blend ? end - length * ra - ease * (1 + ra) / 2 : end - length;

  /// Where the second song is when the first one is gone.
  double get into => start + (length + ease - join) * rb;

  /// The volumes of both songs, when the change begins at [t].
  (Curves, Curves) curves(double t) {
    final done = t + ease + length;
    final mix = t + ease;
    // Both together always have the same power.
    List<Point> out(double x, double y, {double least = 0}) => curve(x, y, (s) {
      final b = max(least, sin(s * pi / 2)), a = cos(s * pi / 2);
      return a / sqrt(a * a + b * b);
    });
    List<Point> into(double x, double y) => curve(x, y, (s) => sin(s * pi / 2));
    switch (kind) {
      case ChangeKind.blend:
        final at = mix + (drop ? length : swap * bar);
        final wide = drop ? bar : bar / 2;
        if (!drop) {
          return (
            Curves(
              low: out(at - beat, at),
              mid: out(at - wide, min(done, at + wide)),
              high: out(mix, done),
            ),
            Curves(
              low: into(at - beat, at),
              mid: into(at - wide, min(done, at + wide)),
              high: into(mix, done),
            ),
          );
        }
        // The quiet start of the new song comes up below the old one, which
        // stays until the new one really begins.
        const under = 0.5;
        final both = 1 / sqrt(1 + under * under);
        final rise = min(2 * bar, length / 2);
        final upA = [
          ...curve(
            mix,
            mix + rise,
            (s) => 1 / sqrt(1 + pow(under * s, 2)),
            n: 6,
          ),
          ...curve(at - wide, at, (s) => both * cos(s * pi / 2), n: 10),
        ];
        final upB = [
          ...curve(
            mix,
            mix + rise,
            (s) => under * s / sqrt(1 + pow(under * s, 2)),
            n: 6,
          ),
          ...curve(
            at - wide,
            at,
            (s) => sqrt(
              pow(under * both * cos(s * pi / 2), 2) + pow(sin(s * pi / 2), 2),
            ),
            n: 10,
          ),
        ];
        return (
          Curves(low: out(at - beat, at), mid: upA, high: upA),
          Curves(low: into(at - beat, at), mid: upB, high: upB),
        );
      case ChangeKind.cut:
        final gone = [(done - 0.008, 1.0), (done, 0.0)];
        final here = [(done - 0.004, 0.0), (done, 1.0)];
        return (
          Curves(
            low: gone,
            mid: gone,
            high: gone,
            // The first repeat falls on the first beat of the new song.
            send: [
              (done - beat * 0.75, 0),
              (done - beat * 0.75 + 0.01, 1),
              (done - 0.01, 1),
              (done, 0),
            ],
            delay: beat * 0.75,
          ),
          Curves(low: here, mid: here, high: here),
        );
      case ChangeKind.exit:
        // The bass goes first, then the rest, while the new song comes up.
        final last = done - bar;
        return (
          Curves(
            low: out(last - beat, last),
            mid: out(last, done - beat),
            high: out(last + beat, done),
            send: [
              (done - beat * 1.75, 0),
              (done - beat * 1.5, 0.8),
              (done - beat, 0.8),
              (done - beat * 0.9, 0),
            ],
            delay: beat * 0.75,
          ),
          Curves(
            low: into(last, last + beat),
            mid: into(last, done - beat),
            high: into(last, done),
          ),
        );
      case ChangeKind.join:
        return (Curves(), Curves());
      case ChangeKind.fade:
        final half = t + length / 2;
        return (
          Curves(
            low: out(half - 0.3, half + 0.3),
            mid: out(t, done),
            high: out(t, done),
          ),
          Curves(
            low: into(half - 0.3, half + 0.3),
            mid: into(t, done),
            high: into(t, done),
          ),
        );
    }
  }

  /// When the second song starts to play, after the change began.
  double get join => switch (kind) {
    ChangeKind.blend => ease,
    ChangeKind.cut => length - 0.004,
    ChangeKind.exit => length - bar,
    ChangeKind.fade || ChangeKind.join => 0,
  };
}
