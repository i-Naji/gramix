import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:gramix/playback/mixing/analysis.dart';
import 'package:gramix/playback/mixing/change.dart';
import 'package:gramix/playback/mixing/planner.dart';
import 'package:gramix/playback/mixing/sound.dart';
import 'package:flutter_test/flutter_test.dart';

/// A made up song: a kick on the first and third beat of a bar, a snare on the
/// others, and another chord in each bar.
Float32List song(
  double seconds, {
  double bpm = 120,
  double first = 0,
  double level = 1,
  int rate = 44100,
  int channels = 2,
}) {
  final out = Float32List((seconds * rate).round() * channels);
  final random = Random(1);
  for (var i = 0; i < out.length ~/ channels; i++) {
    final t = i / rate, beat = (t - first) * bpm / 60;
    var v = 0.0;
    if (beat >= 0) {
      final since = (beat - beat.floor()) * 60 / bpm;
      final bar = beat ~/ 4;
      if (beat.floor().isEven) {
        v += .5 * exp(-since * 18) * sin(2 * pi * 60 * since);
      } else {
        v += .4 * exp(-since * 30) * (random.nextDouble() - .5);
      }
      const chords = [
        [130.81, 261.63, 329.63, 392.0],
        [87.31, 261.63, 349.23, 440.0],
        [98.0, 246.94, 293.66, 392.0],
        [130.81, 261.63, 329.63, 392.0],
      ];
      for (final note in chords[bar % 4]) {
        v += .06 * sin(2 * pi * note * t);
      }
    }
    for (var c = 0; c < channels; c++) {
      out[i * channels + c] = v * level;
    }
  }
  return out;
}

void main() {
  final weights = File('assets/beats/beats.bin').readAsBytesSync();
  late BeatFinder finder;
  setUpAll(() => finder = BeatFinder(weights));
  tearDownAll(() => finder.close());

  T hear<T>(
    Float32List x,
    T Function(Sound) f, {
    int rate = 44100,
    int channels = 2,
    double from = 0,
  }) {
    final s = Sound(x, rate: rate, channels: channels, from: from);
    try {
      return f(s);
    } finally {
      s.close();
    }
  }

  test('finds an even beat to a few ms, at any rate and place', () {
    for (final (rate, channels, from) in [
      (44100, 2, 0.0),
      (48000, 1, 0.0),
      (32000, 2, 100.0),
    ]) {
      final x = song(50, bpm: 100, first: .25, rate: rate, channels: channels);
      final side = hear(
        x,
        (s) => hearStart(s, finder),
        rate: rate,
        channels: channels,
        from: from,
      )!;
      final grid = side.grid!;
      expect(60 / grid.period, closeTo(100, .05));
      final k = (grid.zero - from - .25) / grid.period;
      expect((k - k.round()) * grid.period, closeTo(0, .008));
      expect(side.from, from.round());
      expect(side.key.note, 0);
      expect(side.key.major, isTrue);
    }
  });

  test('is as loud as the standard says', () {
    // A tone of 1 kHz at full level in both channels has 0 LUFS.
    final x = Float32List.fromList([
      for (var i = 0; i < 44100 * 10; i++) ...[
        for (var c = 0; c < 2; c++) sin(2 * pi * 997 * i / 44100),
      ],
    ]);
    final [heard, _, _] = hear(x, (s) => s.levels());
    expect(
      loudness([for (final v in heard) 10 * log(v) / ln10 - .691]),
      closeTo(0, .1),
    );
  });

  test('loud songs get softer, quiet ones stay', () {
    expect(gainOf(-6), closeTo(.5, .01));
    expect(gainOf(-12), 1);
    expect(gainOf(-25), 1);
  });

  test('silence and short sound give nothing', () {
    expect(hear(Float32List(44100 * 60), (s) => hearEnd(s, finder)), isNull);
    expect(hear(song(3), (s) => hearStart(s, finder)), isNull);
    expect(hear(Float32List(0), (s) => hearStart(s, finder)), isNull);
  });

  test('wrong weights are refused', () {
    expect(() => BeatFinder(Uint8List(10)), throwsStateError);
  });

  test('what is known can be kept as text', () {
    final side = hear(song(50), (s) => hearStart(s, finder))!;
    final text = jsonEncode(side.toJson());
    final back = Side.of(jsonDecode(text) as Map<String, dynamic>);
    expect(jsonEncode(back.toJson()), text);
    expect(text.length, lessThan(2000));
  });

  test('two songs of nearly one speed are blended on the beat', () {
    final a = hear(song(60, bpm: 120), (s) => hearEnd(s, finder), from: 100)!;
    final b = hear(song(50, bpm: 122), (s) => hearStart(s, finder))!;
    final plan = planOf(
      (side: a, loudness: loudness(a.heard)),
      (side: b, loudness: loudness(b.heard)),
    );
    expect(plan.kind, ChangeKind.blend);
    // Both on the first beat of a bar.
    final end = plan.end, start = plan.start;
    double off(double t, double bar) => (t / bar - (t / bar).round()) * bar;
    expect(off(end - 100, 2), closeTo(0, .01));
    expect(off(start, 4 * 60 / 122), closeTo(0, .01));
    expect(plan.rb / plan.ra, isNot(1));
  });

  group('without a common beat', () {
    const none = (note: 0, major: true, fit: 0.0, lead: 0.0);
    Heard known(List<double> l, double edge, [Grid? grid]) => (
      side: Side(
        from: 0,
        edge: edge,
        heard: l,
        low: [for (final v in l) v - 4],
        mid: [for (final v in l) v - 3],
        key: none,
        grid: grid,
      ),
      loudness: -10,
    );
    const beat = Grid(period: .5, zero: 0, off: 0, on: 1, bars: 1, four: true);
    List<double> level(double v, int n) => List.filled(n, v);
    final old = known(level(-10, 60), 60, beat);

    test('a song that starts loud lets the old one leave on its beat', () {
      final plan = planOf(old, known(level(-10, 50), 0));
      expect(plan.kind, ChangeKind.exit);
      expect(plan.end % 2, closeTo(0, .01));
      expect(plan.start, 0);
    });

    test('a quiet start plays under the old song', () {
      final next = known([...level(-26, 3), ...level(-10, 47)], 0);
      final plan = planOf(old, next);
      expect(plan.kind, ChangeKind.fade);
      // It is loud by the time the old one is gone, and nothing is missing.
      expect(plan.start, 0);
      expect(plan.length, greaterThan(3));
    });

    test('an old song that fades out by itself is left sooner', () {
      final fading = known([
        ...level(-10, 50),
        for (var i = 0; i < 10; i++) -12.0 - 2 * i,
      ], 60);
      final plan = planOf(fading, known(level(-10, 50), 0));
      expect(plan.kind, ChangeKind.fade);
      expect(plan.end, lessThan(60));
    });
  });
}
