@Timeout(Duration(minutes: 1))
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/change.dart';
import 'package:gramix/playback/mixing/m4a.dart';
import 'package:gramix/playback/mixing/mixer.dart';
import 'package:gramix/playback/mixing/song_stream.dart';
import 'package:gramix/playback/mixing/track.dart';

const _asset = 'package:gramix/playback/mixing/deck_bus.dart';
@Native<Pointer<Void> Function()>(symbol: 'deck_new', assetId: _asset)
external Pointer<Void> _deck();
@Native<Void Function(Pointer<Void>)>(symbol: 'deck_free', assetId: _asset)
external void _free(Pointer<Void> d);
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
>(symbol: 'deck_plan', assetId: _asset)
external int _plan(
  Pointer<Void> d,
  Pointer<Int> counts,
  Pointer<Double> times,
  Pointer<Double> values,
  double delay,
  double feedback,
  double level,
);
@Native<Void Function(Pointer<Void>, Pointer<Float>, UnsignedInt, Double)>(
  symbol: 'deck_test',
  assetId: _asset,
)
external void _filter(Pointer<Void> d, Pointer<Float> x, int n, double time);

/// An MP3 without a sound and without a tag that says how long it is.
Uint8List silence(List<(double, int)> parts) {
  const kinds = {80: 6, 320: 14};
  final out = BytesBuilder();
  for (final (seconds, kbits) in parts) {
    final frame = Uint8List(144000 * kbits ~/ 44100)
      ..setAll(0, [0xff, 0xfb, kinds[kbits]! << 4, 0xc0]);
    for (var i = 0; i < seconds * 44100 / 1152; i++) {
      out.add(frame);
    }
  }
  return out.takeBytes();
}

/// A file whose bytes from [from] to [to] are missing until it is [filled].
class Holed implements ByteSource {
  Holed(this.data, [this.from = 0, this.to = 0]);
  final Uint8List data;
  final int from, to;
  late bool filled = from == to;
  int reads = 0;

  @override
  int get length => data.length;
  @override
  Future<int> here(int offset) async => filled || offset >= to
      ? length - offset
      : offset >= from
      ? 0
      : from - offset;

  @override
  Future<Uint8List> read(int offset, int length, [Stop? stop]) async {
    reads++;
    while (!filled && offset < to && offset + length > from) {
      if (stop?.on ?? false) throw const Stopped();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return Uint8List.sublistView(data, offset, offset + length);
  }
}

/// Plays silent songs for real.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.path,
      );
  var sound = true;
  setUpAll(() async {
    try {
      await SoLoud.instance.init(lowLatency: false);
      SoLoud.instance.deinit();
    } catch (_) {
      sound = false;
    }
  });

  final after = <Cue>[], waits = <bool>[], came = <double>[];
  var ended = false;
  late Change Function(Voice now) how;
  late Mixer mixer;

  void play(String name, Future<void> Function() body) => test(name, () async {
    if (!sound) return markTestSkipped('no sound device');
    after.clear();
    waits.clear();
    came.clear();
    ended = false;
    how = (now) => Change.join(now.track.seconds);
    mixer = Mixer(
      next: () => after.firstOrNull,
      plan: (now, _) => how(now),
      onNext: (_) {
        after.removeAt(0);
        came.add(mixer.time);
      },
      onEnd: () => ended = true,
      onWaiting: waits.add,
    );
    try {
      await body();
    } finally {
      await mixer.stop();
      await mixer.pause();
    }
  });

  Cue cue(ByteSource file) =>
      Cue((from, stop) => StreamTrack.open(file, from, stop));
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  Future<void> until(bool Function() ok) async {
    for (var i = 0; !ok(); i++) {
      if (i > 1500) fail('did not happen');
      await wait(10);
    }
  }

  /// Where the engine is in the current song.
  double real() {
    final v = mixer.on!;
    return v.track.begins +
        SoLoud.instance.getPosition(v.handle).inMicroseconds / 1e6;
  }

  play('a player that is gone at once reads nothing', () async {
    final file = Holed(silence([(5, 80)]));
    final played = mixer.play(cue(file));
    final stopped = mixer.stop();
    expect(await played, isFalse);
    await stopped;
    await wait(100);
    expect(file.reads, 0);
  });

  play('no song comes while a jump waits for its place', () async {
    final file = Holed(silence([(30, 80)]), 50000, 80000), first = cue(file);
    how = (now) => Change.fade(now.track.seconds, length: 2);
    after.add(cue(Holed(silence([(20, 80)]))));
    await mixer.play(first, from: 24);
    await mixer.resume();
    final jump = mixer.seek(6);
    await wait(4500);
    expect(mixer.changing, isFalse);
    expect(came, isEmpty);
    file.filled = true;
    expect(await jump, isTrue);
    await wait(300);
    expect((mixer.on!.cue, after.length), (first, 1));
    expect(mixer.place, closeTo(6.3, .3));
    expect(SoLoud.instance.activeSounds, hasLength(1));
  });

  play('a song is heard to its end if its length is a guess', () async {
    // It seems to have 17 seconds, and the jump lands 6 before the end.
    final file = Holed(silence([(10, 320), (30, 80)]), 400896, 600000);
    await mixer.play(cue(file));
    await mixer.resume();
    expect(mixer.on!.track.seconds, closeTo(17.5, .5));
    expect(await mixer.seek(16), isTrue);
    await wait(4000);
    expect(ended, isFalse);
    await until(() => ended);
    expect(mixer.place, closeTo(22, 1));
  });

  play('a pause while it waits does not move the place', () async {
    final file = Holed(silence([(20, 80)]), 50000, 150000);
    await mixer.play(cue(file), from: 3);
    await mixer.resume();
    await until(() => waits.isNotEmpty);
    await mixer.pause();
    await wait(1200);
    file.filled = true;
    await wait(800);
    await mixer.resume();
    await until(() => waits.length == 2);
    await wait(400);
    expect(waits, [true, false]);
    expect(mixer.place, closeTo(real(), .1));
  });

  play('a short song is followed without a gap', () async {
    after.addAll([
      cue(Holed(silence([(1.5, 80)]))),
      cue(Holed(silence([(9, 80)]))),
    ]);
    await mixer.play(cue(Holed(silence([(3, 80)]))));
    await mixer.resume();
    await until(() => came.length == 2);
    expect(came[1] - came[0], closeTo(1.5, .15));
  });

  play('a pause and a wait while the speed changes', () async {
    how = (now) => now.track.seconds < 25
        ? Change.join(now.track.seconds)
        : const Change(
            ChangeKind.blend,
            end: 24,
            length: 2,
            bar: 1,
            ra: .8,
            rb: .8,
            swap: 1,
          );
    final file = Holed(silence([(20, 80)]), 70000, 150000);
    after.add(cue(file));
    await mixer.play(cue(Holed(silence([(30, 80)]))), from: 17);
    await mixer.resume();
    await until(() => mixer.on!.ramping(mixer.time) != null);
    await wait(500);
    await mixer.pause();
    await wait(4500);
    await mixer.resume();
    await wait(60);
    final v = mixer.on!;
    final (now, _, _) = v.ramping(mixer.time + .07)!;
    expect(now, greaterThan(.9));
    expect(SoLoud.instance.getRelativePlaySpeed(v.handle), closeTo(now, .02));
    await until(() => came.isNotEmpty);
    expect(mixer.changing, isTrue);
    expect(waits, isEmpty);
    await until(() => waits.isNotEmpty);
    expect(mixer.changing, isTrue);
    await until(() => !mixer.changing);
    final place = mixer.place;
    await wait(500);
    expect(mixer.place, place);
    file.filled = true;
    await until(() => waits.length == 2);
    await wait(300);
    expect(mixer.place, closeTo(place + .3, .25));
  });

  play('a file without sound is refused', () async {
    final data = File('assets/rain.m4a').readAsBytesSync();
    final at = String.fromCharCodes(data).indexOf('mdat') + 4;
    final size = ByteData.sublistView(data).getUint32(at - 8) - 8;
    data.fillRange(at, at + size, 0xff);
    await mixer.play(cue(Holed(silence([(5, 80)]))));
    final song = (await SongStream.open(Holed(data), Stop()))!;
    addTearDown(song.close);
    await expectLater(
      song.prepare(0, Stop()).timeout(const Duration(seconds: 5)),
      throwsFormatException,
    );
  });

  test('an M4A is not longer than its sound', () async {
    final data = File('assets/rain.m4a').readAsBytesSync();
    final whole = (await M4aStream.open(Holed(data), Stop()))!.seconds;
    final text = String.fromCharCodes(data), b = ByteData.sublistView(data);
    for (final (name, skip) in [('mdhd', 20), ('elst', 12)]) {
      final at = text.indexOf(name);
      if (at < 0) continue;
      b.setUint32(at + skip, b.getUint32(at + skip) * 2);
    }
    final song = (await M4aStream.open(Holed(data), Stop()))!;
    expect(song.seconds, closeTo(whole, .2));
  });

  test('the curves are on the clock of the sounds', () {
    const block = 2048, part = 512, rate = 44100;
    final d = _deck();
    final counts = calloc<Int>(4), x = calloc<Float>(part * 2);
    final times = calloc<Double>(8), values = calloc<Double>(8);
    for (var i = 0; i < 4; i++) {
      counts[i] = 2;
      times[i * 2] = 1;
      times[i * 2 + 1] = 1.0005;
      values[i * 2] = i == 3 ? 0 : 1;
    }
    expect(_plan(d, counts, times, values, .4, 0, 0), 1);
    var last = 0;
    for (var n = 0; n < 30 * block; n += part) {
      for (var i = 0; i < part * 2; i++) {
        x[i] = ((n + i % part) ~/ 5).isEven ? .5 : -.5;
      }
      // The engine tells the end of a block for all of its parts.
      _filter(d, x, part, (n ~/ block + 1) * block / rate);
      for (var i = 0; i < part; i++) {
        if (x[i].abs() > .1) last = n + i;
      }
    }
    _free(d);
    for (final p in [counts, x, times, values]) {
      calloc.free(p);
    }
    expect(last, closeTo(rate, 100));
  });
}
