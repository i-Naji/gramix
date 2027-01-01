import 'dart:math';

import 'package:gramix/playback/mixing/analysis.dart';
import 'package:gramix/playback/mixing/change.dart';

/// What a plan needs to know about a song.
typedef Heard = ({Side side, double loudness});

double _at(List<double> l, Side s, double t) =>
    l[min(max(t.floor() - s.from, 0), l.length - 1)];

/// 1 if two keys fit, 0 if that is unknown, -1 if they clash.
int harmony(Key a, Key b) {
  if (min(a.fit, b.fit) < 0.6 || min(a.lead, b.lead) < 0.04) return 0;
  int place(Key k) => (k.major ? k.note : k.note + 3) * 7 % 12;
  final way = (place(a) - place(b)) % 12;
  final gap = min(way, 12 - way);
  return gap == 0 || gap == 1 && a.major == b.major ? 1 : -1;
}

/// When a song is first at its level and stays there.
double? entryOf(Heard h) {
  final k = h.side.heard, l = h.loudness;
  for (var t = 0; t < min(26, k.length - 6); t++) {
    if (k[t] > l - 7 && k.sublist(t, t + 5).reduce(min) > l - 11) {
      return t.toDouble();
    }
  }
  return null;
}

double _mean(Iterable<double> l) => l.reduce((a, b) => a + b) / l.length;

/// A clear step up in the first part, such as a drop.
double? riseOf(Heard h) {
  final k = h.side.heard;
  double? at;
  var best = 5.0;
  for (var t = h.side.edge.floor() + 6; t < min(24, k.length - 6); t++) {
    final after = k.sublist(t, t + 4);
    final up = _mean(after) - _mean(k.sublist(t - 4, t));
    if (up > best && after.reduce(min) > h.loudness - 5) {
      (best, at) = (up, t.toDouble());
    }
  }
  return at;
}

/// Plans how [a] goes over into [b]. [a] is the end of a song, [b] the start
/// of the next one.
Change planOf(Heard a, Heard b) {
  final sa = a.side, sb = b.side, lb = b.loudness;
  final over = sa.edge, begin = sb.edge;
  final fit = harmony(sa.key, sb.key);
  final ga = (sa.grid?.sure ?? false) ? sa.grid : null;
  final gb = (sb.grid?.sure ?? false) ? sb.grid : null;
  final drop = riseOf(b);
  if (ga != null && gb != null) {
    final blend = _blend(a, b, ga, gb, fit, drop);
    if (blend != null) return blend;
  }

  bool full(Heard h, double t) =>
      _at(h.side.heard, h.side, t) > h.loudness - 6 &&
      _at(h.side.low, h.side, t) > h.loudness - 14;
  final up = entryOf(b);
  final skip = up != null && up - begin <= 14 && up - begin > 3;
  var enter = skip ? up : begin;
  if (!skip &&
      up != null &&
      up > begin + 8 &&
      _mean([for (var t = 0; t < 8; t++) _at(sb.heard, sb, begin + t)]) <
          lb - 16) {
    // Almost silent: keep only the last seconds of that.
    enter = up - 6;
  }
  final from = skip ? begin : enter;
  if (ga != null) {
    final bar = 4 * ga.period;
    final end = ga.zero + ((over + 0.3 - ga.zero) / bar).floor() * bar;
    if (gb != null) {
      final other = 4 * gb.period;
      final on = gb.zero + ((enter - 0.15 - gb.zero) / other).ceil() * other;
      if (full(a, end - 2) &&
          full(a, end - 1) &&
          full(b, on) &&
          full(b, on + 1)) {
        return Change(
          ChangeKind.cut,
          bar: bar,
          length: bar,
          end: end,
          start: max(on, 0.0),
        );
      }
    }
    if (full(a, end - 2) || full(a, end - 1)) {
      return Change(
        ChangeKind.exit,
        bar: bar,
        length: 2 * bar,
        end: end,
        start: max(0.0, skip ? enter - bar : from - 0.05),
      );
    }
  }
  final length = fit < 0 ? 4.0 : 6.0;
  return Change(
    ChangeKind.fade,
    length: length,
    end: over + 1,
    start: max(0.0, enter - (skip ? length * 0.6 : 0.05)),
  );
}

Change? _blend(Heard a, Heard b, Grid ga, Grid gb, int fit, double? drop) {
  final sa = a.side, sb = b.side, la = a.loudness, lb = b.loudness;
  final over = sa.edge, begin = sb.edge;
  // A song can have twice the beats of the other.
  final (times, r) = [
    for (final f in [0.5, 1.0, 2.0]) (f, gb.period * f / ga.period),
  ].reduce((p, q) => log(q.$2).abs() < log(p.$2).abs() ? q : p);
  final gap = log(r).abs();
  if (gap > 0.105) return null;
  final share = gap <= 0.03 ? 0.0 : 0.5;
  // The speed of both songs while they play together.
  final ra = pow(r, -share).toDouble(), rb = pow(r, 1 - share).toDouble();
  final bar = 4 * ga.period / ra;
  final barA = 4 * ga.period, barB = 4 * gb.period * times;
  final stepB = 4 * gb.period;
  final first = gb.zero + ((begin - 0.12 - gb.zero) / stepB).ceil() * stepB;
  final last = ga.zero + ((over + 0.3 - ga.zero) / barA).floor() * barA;
  var best = double.infinity;
  late int bars;
  late double end, start;
  for (final n in fit > 0 ? const [2, 4, 8] : const [2, 4]) {
    for (var back = 0; back < 9; back++) {
      final to = last - back * barA;
      for (var j = 0; j < 13; j++) {
        final at = first + j * stepB;
        if (at + n * barB > begin + 40 || at > begin + 25) continue;
        var late = 0.0;
        if (drop != null) {
          // A quiet start runs under the old song, and the drop lands where
          // that ends.
          late = (at + n * barB - drop).abs() / barB;
          if (late > 0.6) continue;
        }
        var cost =
            0.1 * late +
            0.02 * (over - to) +
            0.018 * (at - first) -
            const {2: 0.0, 4: 0.12, 8: 0.16}[n]!;
        var clash = 0.0;
        for (var i = 0; i < n * 2; i++) {
          final q = (i + 0.5) / (n * 2);
          final ta = to - n * barA * (1 - q), tb = at + n * barB * q;
          final ma = _at(sa.mid, sa, ta) - la, mb = _at(sb.mid, sb, tb) - lb;
          clash +=
              max(0, min(ma, mb) + 14) / 14 * bar / 2 * pow(sin(pi * q), 2);
          final both =
              pow(10, (_at(sa.heard, sa, ta) - la) / 10) * (1 - q) +
              pow(10, (_at(sb.heard, sb, tb) - lb) / 10) * q;
          cost += 0.02 * max(0, -10 * log(both + 1e-9) / ln10 - 7) / n;
        }
        final after = [
          for (var t = 0; t < 9; t++) _at(sb.heard, sb, at + n * barB + t) - lb,
        ];
        cost +=
            0.04 * max(0, -after.reduce(min) - 9) +
            0.04 * max(0, -_mean(after) - 6) +
            clash * const {1: 0.008, 0: 0.018, -1: 0.035}[fit]!;
        if (cost < best) (best, bars, end, start) = (cost, n, to, at);
      }
    }
  }
  if (best >= 0.75) return null;
  // The bass changes hands on the bar where the new one has some.
  var swap = bars > 2 ? bars - 1 : 1;
  for (var i = bars ~/ 2; i < bars; i++) {
    if (_at(sb.low, sb, start + (i + 0.5) * barB) > lb - 10) {
      swap = i;
      break;
    }
  }
  return Change(
    ChangeKind.blend,
    end: end,
    start: start,
    length: bars * bar,
    bar: bar,
    ra: ra,
    rb: rb,
    swap: (drop == null ? swap : bars).toDouble(),
    drop: drop != null,
  );
}
