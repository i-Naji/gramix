import 'dart:math';
import 'dart:typed_data';

import 'package:gramix/playback/mixing/sound.dart';

double _db(num power) => 10 * log(power + 1e-12) / ln10;
double _round(double v, int digits) => double.parse(v.toStringAsFixed(digits));

/// An even beat through one part of a song.
class Grid {
  const Grid({
    required this.period,
    required this.zero,
    required this.off,
    required this.on,
    required this.bars,
    required this.four,
  });

  Grid.of(Map<String, dynamic> j)
    : period = (j['period'] as num).toDouble(),
      zero = (j['zero'] as num).toDouble(),
      off = (j['off'] as num).toDouble(),
      on = (j['on'] as num).toDouble(),
      bars = (j['bars'] as num).toDouble(),
      four = j['four'] as bool;

  /// Seconds from beat to beat, and when a bar begins.
  final double period, zero;

  /// How many ms the beats are off, and the share of them that fits.
  final double off, on;

  /// The share of bars that begin where the others say.
  final double bars;

  /// Whether a bar has four beats.
  final bool four;

  bool get sure => on > 0.85 && bars >= 0.6 && off < 25 && four;

  Map<String, dynamic> toJson() => {
    'period': _round(period, 6),
    'zero': _round(zero, 4),
    'off': _round(off, 1),
    'on': _round(on, 2),
    'bars': _round(bars, 2),
    'four': four,
  };
}

/// The key of one part. [note] 0 is C.
typedef Key = ({int note, bool major, double fit, double lead});

/// What is known about the start or the end of a song.
class Side {
  const Side({
    required this.from,
    required this.edge,
    required this.heard,
    required this.low,
    required this.mid,
    required this.key,
    required this.grid,
  });

  Side.of(Map<String, dynamic> j)
    : from = j['from'] as int,
      edge = (j['edge'] as num).toDouble(),
      heard = _list(j['heard']),
      low = _list(j['low']),
      mid = _list(j['mid']),
      key = (
        note: (j['key'] as List)[0] as int,
        major: (j['key'] as List)[1] as bool,
        fit: ((j['key'] as List)[2] as num).toDouble(),
        lead: ((j['key'] as List)[3] as num).toDouble(),
      ),
      grid = j['grid'] == null
          ? null
          : Grid.of(j['grid'] as Map<String, dynamic>);

  static List<double> _list(Object? l) => [
    for (final v in l! as List) (v as num).toDouble(),
  ];

  /// The second of the song that the lists begin with.
  final int from;

  /// Where the music really begins, or is really over.
  final double edge;

  /// Decibels in each second: as heard, of the bass, and of the middle.
  final List<double> heard, low, mid;
  final Key key;
  final Grid? grid;

  Map<String, dynamic> toJson() => {
    'from': from,
    'edge': _round(edge, 2),
    'heard': heard,
    'low': low,
    'mid': mid,
    'key': [key.note, key.major, _round(key.fit, 2), _round(key.lead, 3)],
    'grid': grid?.toJson(),
  };
}

/// How loud a song is to the ear, from the levels of some of its seconds.
double loudness(Iterable<double> heard) {
  final all = [
    for (final v in heard)
      if (v > -70) pow(10, v / 10),
  ];
  if (all.isEmpty) return -70;
  final gate = all.reduce((a, b) => a + b) / all.length / 10;
  final kept = all.where((v) => v > gate).toList();
  return _db(kept.reduce((a, b) => a + b) / kept.length);
}

/// How loud a whole song is, as far as its ends can tell. The middle is mostly
/// a little louder than both together. With the start alone, which can be
/// quiet, its louder half says more. Measured on 76 songs: 0.5 dB off on
/// average with both ends, 0.9 dB with the start.
double loudnessOf(Side start, [Side? end]) {
  if (end != null) return loudness([...start.heard, ...end.heard]) + .2;
  final all = [
    for (final v in start.heard)
      if (v > -70) pow(10, v / 10),
  ]..sort();
  if (all.isEmpty) return -70;
  final loud = all.sublist(all.length ~/ 2);
  return _db(loud.reduce((a, b) => a + b) / loud.length) - .5;
}

/// The volume that makes loud songs about as loud as the others. Quiet ones stay
/// as they are, since more would distort them.
double gainOf(double loudness) =>
    min(1, pow(10, (-12 - loudness) / 20).toDouble());

/// How much of the start and of the end of a song is needed, in seconds.
const headLength = 50.0, tailLength = 60.0;

/// Listens to the start of a song. Null if it is silent or too short.
Side? hearStart(Sound s, BeatFinder f) {
  final level = _Level(s);
  if (level.none) return null;
  final quiet = level.seconds.indexWhere((v) => v > level.loud - 22);
  final begin = max(s.from + max(0, quiet), level.first);
  return _side(s, f, begin, begin - 0.1, begin + 45, s.from, s.from + 45);
}

/// Listens to the end of a song, up to its last sample.
Side? hearEnd(Sound s, BeatFinder f) {
  final level = _Level(s);
  if (level.none) return null;
  final db = level.seconds;
  double at(int i) => db[i.clamp(0, db.length - 1)];
  var body = -1;
  // A long quiet end: take the loudest there is.
  for (var under = 7; body < 0; under += 3) {
    body = db.length - 1;
    while (body >= 0 &&
        (at(body - 1) + at(body) + at(body + 1)) / 3 <= level.loud - under) {
      body--;
    }
  }
  final over = min(s.from + body + 1, level.last);
  final end = s.from + s.seconds;
  return _side(s, f, over, over - 45, over + 1, end - 60, end - 8);
}

/// Loudness in one channel, second by second.
class _Level {
  _Level(Sound s) {
    final x = s.mono;
    double power(int from, int n) {
      var sum = 0.0;
      for (var i = from; i < from + n; i++) {
        sum += x[i] * x[i];
      }
      return sum / n;
    }

    const second = Sound.half, piece = 441;
    seconds = [
      for (var i = 0; i + second <= x.length; i += second)
        max(-120, _db(power(i, second))),
    ];
    none = seconds.length < 8 || seconds.reduce(max) < -60;
    if (none) return;
    final top = seconds.reduce(max) - 20;
    final loudest = seconds.where((v) => v > top);
    loud = _db(
      loudest.map((v) => pow(10, v / 10)).reduce((a, b) => a + b) /
          loudest.length,
    );
    final pieces = x.length ~/ piece;
    bool sounds(int i) => _db(power(i * piece, piece)) > loud - 35;
    var a = 0, b = pieces - 1;
    while (a < b && !sounds(a)) {
      a++;
    }
    while (b > a && !sounds(b)) {
      b--;
    }
    first = s.from + a / 50;
    last = s.from + (b + 1) / 50;
  }

  late final List<double> seconds;
  late final bool none;
  late final double loud, first, last;
}

Side _side(
  Sound s,
  BeatFinder f,
  double edge,
  double begin,
  double end,
  double keyFrom,
  double keyTo,
) {
  final [heard, low, mid] = [
    // The offset is part of the standard for loudness.
    for (final l in s.levels()) [for (final v in l) _round(_db(v) - .691, 1)],
  ];
  return Side(
    from: s.from.round(),
    edge: edge,
    heard: heard,
    low: low,
    mid: mid,
    key: keyOf(s.notes(keyFrom, keyTo)),
    grid: _grid(s, f, begin, end),
  );
}

const _major = [
  6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88, //
];
const _minor = [
  6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17, //
];

double _alike(List<double> a, List<double> b, int turn) {
  double mean(List<double> l) => l.reduce((a, b) => a + b) / l.length;
  final ma = mean(a), mb = mean(b);
  var ab = 0.0, aa = 0.0, bb = 0.0;
  for (var i = 0; i < a.length; i++) {
    final x = a[i] - ma, y = b[(i - turn) % b.length] - mb;
    ab += x * y;
    aa += x * x;
    bb += y * y;
  }
  return aa == 0 ? 0 : ab / sqrt(aa * bb);
}

/// The key that fits best to how strong the 12 notes are.
Key keyOf(List<double> notes) {
  final all = [
    for (var k = 0; k < 12; k++) ...[
      (note: k, major: true, fit: _alike(notes, _major, k)),
      (note: k, major: false, fit: _alike(notes, _minor, k)),
    ],
  ]..sort((a, b) => b.fit.compareTo(a.fit));
  final best = all.first;
  return (
    note: best.note,
    major: best.major,
    fit: best.fit,
    lead: best.fit - all[1].fit,
  );
}

double _median(List<double> l) {
  final s = [...l]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The highest places above 0, in seconds.
List<double> _peaks(Float32List v, double from) {
  final at = <int>[];
  var last = -9;
  for (var i = 0; i < v.length; i++) {
    if (v[i] <= 0) continue;
    var top = true;
    for (var j = max(0, i - 3); j <= min(v.length - 1, i + 3); j++) {
      if (v[j] > v[i]) top = false;
    }
    if (!top) continue;
    if (i - last > 1) at.add(i);
    last = i;
  }
  return [for (final i in at) from + i / 50];
}

Grid? _grid(Sound s, BeatFinder f, double begin, double end) {
  // The model wants to hear a little around it.
  final from = max(begin - 1, s.from);
  final found = s.beats(f, from, end + 1);
  if (found == null) return null;
  // The first sample can be between two.
  final start = s.from + ((from - s.from) * Sound.half).round() / Sound.half;
  final beats = _peaks(found.$1, start);
  final downs = <double>{
    if (beats.isNotEmpty)
      for (final d in _peaks(found.$2, start))
        beats.reduce((a, b) => (a - d).abs() <= (b - d).abs() ? a : b),
  }.toList();
  final grid = gridOf(beats, downs, begin, end);
  if (grid == null) return null;
  return _sharpen(s, grid, begin, end);
}

/// Lays an even grid over the beats. Null if they don't fit one.
Grid? gridOf(List<double> beats, List<double> downs, double lo, double hi) {
  final b = [
    for (final t in beats)
      if (t >= lo && t <= hi) t,
  ];
  if (b.length < 12) return null;
  var period = _median([for (var i = 1; i < b.length; i++) b[i] - b[i - 1]]);
  var zero = 0.0;
  var fits = <int>[];
  var off = 0.0;
  final middle = b[b.length ~/ 2];
  for (var round = 0; round < 4; round++) {
    final n = [for (final t in b) ((t - middle) / period).roundToDouble()];
    fits = [for (var i = 0; i < b.length; i++) i];
    late double slope;
    for (var i = 0; i < 3; i++) {
      final count = fits.length;
      final mx = fits.fold(0.0, (s, k) => s + n[k]) / count;
      final my = fits.fold(0.0, (s, k) => s + b[k]) / count;
      final xx = fits.fold(0.0, (s, k) => s + pow(n[k] - mx, 2));
      final xy = fits.fold(0.0, (s, k) => s + (n[k] - mx) * (b[k] - my));
      if (xx == 0) return null;
      slope = xy / xx;
      zero = my - slope * mx;
      double error(int k) => (b[k] - zero - slope * n[k]).abs();
      fits = [
        for (var k = 0; k < b.length; k++)
          if (error(k) < 0.06) k,
      ];
      if (fits.length < 8) return null;
      off = sqrt(fits.fold(0.0, (s, k) => s + pow(error(k), 2)) / fits.length);
    }
    final same = (slope - period).abs() < 1e-5;
    period = slope;
    if (same) break;
  }
  if (period < 0.15) return null;
  final votes = [0, 0, 0, 0];
  for (final d in downs) {
    if (d < lo || d > hi) continue;
    final k = (d - zero) / period;
    if ((k - k.round()).abs() < 0.15) votes[k.round() % 4]++;
  }
  final total = votes.reduce((a, b) => a + b);
  if (total < 3) return null;
  final most = votes.reduce(max);
  return Grid(
    period: period,
    zero: zero + votes.indexOf(most) * period,
    off: off * 1000,
    on: fits.length / b.length,
    bars: most / total,
    four: _perBar(beats, downs) == 4,
  );
}

/// How many beats most bars have.
int _perBar(List<double> beats, List<double> downs) {
  final counts = <int, int>{};
  for (var i = 1; i < downs.length; i++) {
    final n = beats.indexOf(downs[i]) - beats.indexOf(downs[i - 1]);
    counts[n] = (counts[n] ?? 0) + 1;
  }
  var best = 0;
  for (final MapEntry(key: n, value: c) in counts.entries) {
    final top = counts[best] ?? 0;
    if (c > top || c == top && n < best) best = n;
  }
  return best;
}

/// Moves a grid onto the attacks. The model is right to 20 ms, many beats
/// together say the rest.
Grid _sharpen(Sound s, Grid g, double lo, double hi) {
  final a = max(s.from, lo), step = 64 / s.rate;
  final e = s.attacks(a, hi);
  final wide = (0.045 / step).floor();
  final sum = Float64List(2 * wide + 1);
  final first = ((a + 0.1 - g.zero) / g.period).ceil();
  final last = ((hi - 0.1 - g.zero) / g.period).floor();
  for (var n = first; n < last; n++) {
    final k = ((g.zero + n * g.period - a) / step).round();
    if (k < wide || k + wide >= e.length) continue;
    for (var i = 0; i < sum.length; i++) {
      sum[i] += e[k - wide + i];
    }
  }
  const window = [0.25, 0.75, 1.0, 0.75, 0.25];
  var top = 0, best = double.negativeInfinity;
  for (var i = 0; i < sum.length; i++) {
    var v = 0.0;
    for (var j = -2; j <= 2; j++) {
      if (i + j >= 0 && i + j < sum.length) v += sum[i + j] * window[j + 2];
    }
    if (v > best) (top, best) = (i, v);
  }
  return Grid(
    period: g.period,
    zero: g.zero + (top - wide) * step,
    off: g.off,
    on: g.on,
    bars: g.bars,
    four: g.four,
  );
}
