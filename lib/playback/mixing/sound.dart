@DefaultAsset('package:gramix/playback/mixing/sound.dart')
library;

import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:gramix/playback/mixing/bytes.dart';

@Native<Pointer<Void> Function(Pointer<Uint8>, Int64)>(symbol: 'beats_new')
external Pointer<Void> _new(Pointer<Uint8> bytes, int size);
@Native<Void Function(Pointer<Void>)>(symbol: 'beats_free')
external void _free(Pointer<Void> net);
@Native<
  Int Function(
    Pointer<Void>,
    Pointer<Float>,
    Int32,
    Pointer<Float>,
    Pointer<Float>,
  )
>(symbol: 'beats_of')
external int _beats(
  Pointer<Void> net,
  Pointer<Float> x,
  int n,
  Pointer<Float> beat,
  Pointer<Float> down,
);
@Native<
  Int32 Function(Pointer<Float>, Int32, Int32, Int32, Pointer<Float>, Int32)
>(symbol: 'sound_half')
external int _half(
  Pointer<Float> x,
  int n,
  int channels,
  int rate,
  Pointer<Float> out,
  int most,
);
@Native<
  Int Function(
    Pointer<Float>,
    Int32,
    Int32,
    Int32,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
  )
>(symbol: 'sound_levels')
external int _levels(
  Pointer<Float> x,
  int n,
  int channels,
  int rate,
  Pointer<Float> heard,
  Pointer<Float> low,
  Pointer<Float> mid,
);
@Native<Int Function(Pointer<Float>, Int32, Pointer<Double>)>(
  symbol: 'sound_notes',
)
external int _notes(Pointer<Float> x, int n, Pointer<Double> out);
@Native<Int32 Function(Pointer<Float>, Int32, Int32, Pointer<Float>)>(
  symbol: 'sound_attacks',
)
external int _attacks(
  Pointer<Float> x,
  int n,
  int channels,
  Pointer<Float> out,
);

typedef _Decode =
    Int64 Function(
      Pointer<Uint8>,
      Int64,
      Pointer<Pointer<Float>>,
      Pointer<Int32>,
      Pointer<Int32>,
    );
@Native<_Decode>(symbol: 'decode_mp3')
external int _mp3(
  Pointer<Uint8> bytes,
  int size,
  Pointer<Pointer<Float>> out,
  Pointer<Int32> rate,
  Pointer<Int32> channels,
);
@Native<_Decode>(symbol: 'decode_aac')
external int _aac(
  Pointer<Uint8> bytes,
  int size,
  Pointer<Pointer<Float>> out,
  Pointer<Int32> rate,
  Pointer<Int32> channels,
);

/// Finds beats. Made and used in one isolate, as it keeps memory of its own.
class BeatFinder {
  /// [weights] is the file assets/beats.bin.
  BeatFinder(Uint8List weights) {
    final bytes = malloc<Uint8>(weights.length);
    bytes.asTypedList(weights.length).setAll(0, weights);
    _net = _new(bytes, weights.length);
    malloc.free(bytes);
    if (_net == nullptr) throw StateError('these are not the weights');
  }

  late final Pointer<Void> _net;

  void close() => _free(_net);
}

/// A piece of a song in memory. [close] it after use.
class Sound {
  /// [samples] has the channels side by side. [from] is the second of the song
  /// it starts with.
  factory Sound(
    Float32List samples, {
    required int rate,
    required int channels,
    required double from,
  }) {
    final all = malloc<Float>(max(1, samples.length));
    all.asTypedList(samples.length).setAll(0, samples);
    return Sound._(all, 0, samples.length ~/ channels, rate, channels, from);
  }

  Sound._(
    this._memory,
    int skip,
    this.frames,
    this.rate,
    this.channels,
    this.from,
  ) : _all = _memory + skip * channels {
    final most = (frames / rate * half).ceil() + 1;
    _mono = malloc<Float>(most);
    _count = _half(_all, frames, channels, rate, _mono, most);
    if (_count < 0) {
      close();
      throw StateError('no memory for the sound');
    }
  }

  /// Decodes [piece] from the full second [from] on, or the first one that is
  /// in it, up to [to]. Null if that can't be done.
  static Sound? of(Piece piece, int from, [double to = double.infinity]) {
    final bytes = malloc<Uint8>(piece.bytes.length);
    final out = calloc<Pointer<Float>>();
    final about = calloc<Int32>(2);
    try {
      bytes.asTypedList(piece.bytes.length).setAll(0, piece.bytes);
      final n = (piece.mp3 ? _mp3 : _aac)(
        bytes,
        piece.bytes.length,
        out,
        about,
        about + 1,
      );
      if (n <= 0) return null;
      final rate = about[0], first = max(from, piece.begins.ceil());
      final skip = ((first - piece.begins) * rate).round();
      final all = to.isInfinite
          ? n - skip
          : min(n - skip, ((to - first) * rate).round());
      if (all < rate) {
        malloc.free(out.value);
        return null;
      }
      return Sound._(out.value, skip, all, rate, about[1], first.toDouble());
    } finally {
      malloc.free(bytes);
      calloc
        ..free(out)
        ..free(about);
    }
  }

  static const half = 22050;

  final int rate, channels, frames;
  final double from;
  final Pointer<Float> _memory, _all;
  late final Pointer<Float> _mono;
  late final int _count;

  double get seconds => frames / rate;

  /// One channel at 22050 Hz.
  Float32List get mono => _mono.asTypedList(max(0, _count));

  (int, int) _part(double begin, double end, int rate, int count) {
    final a = ((begin - from) * rate).round().clamp(0, count);
    return (a, ((end - from) * rate).round().clamp(a, count) - a);
  }

  /// How sure a beat and a first beat of a bar is, 50 times a second between
  /// two seconds of the song. Null if that is too short.
  (Float32List, Float32List)? beats(BeatFinder f, double begin, double end) {
    final (at, n) = _part(begin, end, half, _count);
    if (n < half) return null;
    final rows = n ~/ 441 + 1;
    final out = malloc<Float>(rows * 2);
    try {
      if (_beats(f._net, _mono + at, n, out, out + rows) == 0) return null;
      final all = Float32List.fromList(out.asTypedList(rows * 2));
      return (all.sublist(0, rows), all.sublist(rows));
    } finally {
      malloc.free(out);
    }
  }

  /// The power in each second: as heard, of the bass, and of the middle.
  List<Float32List> levels() {
    final n = frames ~/ rate;
    final out = malloc<Float>(max(1, n * 3));
    try {
      if (_levels(_all, frames, channels, rate, out, out + n, out + 2 * n) ==
          0) {
        throw StateError('no memory for the levels');
      }
      return [
        for (var i = 0; i < 3; i++)
          Float32List.fromList((out + i * n).asTypedList(n)),
      ];
    } finally {
      malloc.free(out);
    }
  }

  /// How strong each of the 12 notes is.
  List<double> notes(double begin, double end) {
    final (at, n) = _part(begin, end, half, _count);
    final out = calloc<Double>(12);
    try {
      if (n > half) _notes(_mono + at, n, out);
      return [...out.asTypedList(12)];
    } finally {
      calloc.free(out);
    }
  }

  /// How much louder it gets every 64 samples.
  Float32List attacks(double begin, double end) {
    final (at, n) = _part(begin, end, rate, frames);
    final out = malloc<Float>(max(1, n ~/ 64));
    try {
      final m = _attacks(_all + at * channels, n, channels, out);
      return Float32List.fromList(out.asTypedList(m));
    } finally {
      malloc.free(out);
    }
  }

  void close() {
    malloc
      ..free(_memory)
      ..free(_mono);
  }
}
