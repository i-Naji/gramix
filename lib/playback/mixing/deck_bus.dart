// The library calls its native filters experimental.
// ignore_for_file: experimental_member_use
@DefaultAsset('package:gramix/playback/mixing/deck_bus.dart')
library;

import 'dart:ffi';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

@Native<Pointer<Void> Function()>(symbol: 'deck_new')
external Pointer<Void> _new();
@Native<Pointer<Void> Function()>(symbol: 'deck_callback')
external Pointer<Void> _callback();
@Native<
  Int Function(
    Pointer<Void>,
    Pointer<Int>,
    Pointer<Double>,
    Pointer<Double>,
    Double,
    Double,
    Double,
  )
>(symbol: 'deck_plan')
external int _plan(
  Pointer<Void> d,
  Pointer<Int> counts,
  Pointer<Double> times,
  Pointer<Double> values,
  double delay,
  double feedback,
  double level,
);

typedef Point = (double, double);

/// Volume curves of one song on the audio clock. Before the first point and
/// after the last one the volume stays.
class Curves {
  Curves({
    this.low = const [],
    this.mid = const [],
    this.high = const [],
    this.send = const [],
    this.delay = 0.4,
  });
  final List<Point> low, mid, high, send;
  final double delay;

  /// From where the volumes are at [t] back to the whole song.
  Curves released(double t) {
    List<Point> up(List<Point> l) =>
        l.isEmpty ? l : [(t, at(l, t)), (t + .08, 1)];
    return Curves(low: up(low), mid: up(mid), high: up(high), delay: delay);
  }

  static double at(List<Point> l, double t) {
    if (t <= l.first.$1) return l.first.$2;
    for (var i = 1; i < l.length; i++) {
      final (from, a) = l[i - 1];
      final (to, b) = l[i];
      if (t < to) return a + (b - a) * (t - from) / (to - from);
    }
    return l.last.$2;
  }

  Curves later(double by) {
    List<Point> move(List<Point> l) => [for (final (t, v) in l) (t + by, v)];
    return Curves(
      low: move(low),
      mid: move(mid),
      high: move(high),
      send: move(send),
      delay: delay,
    );
  }
}

/// A curve in [n] steps. [f] gets 0 to 1.
List<Point> curve(
  double from,
  double to,
  double Function(double) f, {
  int n = 14,
}) => [for (var i = 0; i <= n; i++) (from + (to - from) * i / n, f(i / n))];

/// The bus of one deck. It runs on when the song has ended, for the echo.
class DeckBus {
  DeckBus(String name) : bus = Bus(name: name), _deck = _new() {
    if (_deck == nullptr) throw StateError('no memory for the deck');
    bus.filters.customFilter(0)
      ..activate()
      ..setNativeCallback(
        callbackAddress: _callback().address,
        userdataAddress: _deck.address,
      );
    handle = bus.playOnEngine();
    SoLoud.instance.setProtectVoice(handle, true);
  }

  final Bus bus;
  final Pointer<Void> _deck;
  late final SoundHandle handle;
  Curves curves = Curves();

  void set(Curves c) {
    curves = c;
    final lanes = [c.low, c.mid, c.high, c.send];
    final all = [for (final l in lanes) ...l];
    final counts = calloc<Int>(4);
    final times = calloc<Double>(max(1, all.length)),
        values = calloc<Double>(max(1, all.length));
    try {
      for (var i = 0; i < 4; i++) {
        counts[i] = lanes[i].length;
      }
      for (var i = 0; i < all.length; i++) {
        times[i] = all[i].$1;
        values[i] = all[i].$2;
      }
      if (_plan(_deck, counts, times, values, c.delay, 0.4, 0.3) == 0)
        throw StateError('too many points');
    } finally {
      calloc
        ..free(counts)
        ..free(times)
        ..free(values);
    }
  }
}
