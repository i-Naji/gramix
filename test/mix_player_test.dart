@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/mixing/analysis.dart';
import 'package:gramix/playback/mixing/change.dart';
import 'package:gramix/playback/mixing/ear.dart';
import 'package:gramix/playback/mixing/mix_player.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/remote_bytes.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import 'fake_player.dart';

/// Plays the two sample songs for real, but without a sound.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.path,
      );
  late Playback audio;
  late MixPlayer mixer;
  late ControlledPlayer usual;
  var sound = true;

  setUpAll(() async {
    try {
      await SoLoud.instance.init(lowLatency: false);
      SoLoud.instance.deinit();
    } catch (_) {
      sound = false;
    }
  });

  Playable song(
    int id,
    String file, {
    double speed = double.infinity,
    String artist = '',
  }) {
    final data = File('assets/$file').readAsBytesSync();
    return (
      song: Song(
        messageId: id,
        size: data.length,
        duration: 60,
        title: '$id',
        artist: artist,
        mime: file.endsWith('mp3') ? 'audio/mpeg' : 'audio/mp4',
      ),
      open: () => _Coming(data, 'assets/$file', speed),
      cover: null,
    );
  }

  Future<void> until(bool Function() ok, [int seconds = 12]) async {
    final watch = Stopwatch()..start();
    while (!ok()) {
      if (watch.elapsed.inSeconds >= seconds) fail('did not happen');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  double at() => audio.place.inMilliseconds / 1000;
  double length() => mixer.duration!.inMilliseconds / 1000;
  Duration sec(double s) => Duration(milliseconds: (s * 1000).round());

  Ear? ear;
  void play(String name, Future<void> Function() body) => test(name, () async {
    if (!sound) return markTestSkipped('no sound device');
    usual = ControlledPlayer()..duration = const Duration(seconds: 60);
    audio = Playback(
      createPlayer: () => usual,
      createMixer: () => mixer = MixPlayer(fade: 3, ear: ear)..setVolume(0),
    )..mixes = true;
    try {
      await body();
    } finally {
      await audio.stop();
      await mixer.dispose();
    }
  });

  play('a song goes over into the next one', () async {
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => !audio.loading.value && audio.mix.value != null);
    final mix = audio.mix.value!, all = length();
    expect(mix.from, Duration.zero);
    expect(mix.to.inMilliseconds / 1000, closeTo(all - .3, .1));
    expect((mix.to - mix.out!).inMilliseconds, 3000);
    await audio.seek(sec(all - 6));
    await until(() => mixer.mixer.changing);
    // The first song is the current one until it is gone.
    expect(audio.playQueue.value.current!.item.song.title, '1');
    await until(() => audio.playQueue.value.current!.item.song.title == '2');
    expect(at(), closeTo(3, .3));
    await until(() => audio.mix.value?.into == const Duration(seconds: 3));
    expect(audio.mix.value!.out, isNull);
    expect(mixer.mixer.notes, isEmpty);
    // Our count of the place is the one of the player.
    await wait(400);
    final before = at();
    await wait(1000);
    expect(at() - before, closeTo(1, .15));
  });

  play('songs that were listened to are mixed on the beat', () async {
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => !audio.loading.value && audio.mix.value != null);
    final all = length();
    // As if both had 120 beats a minute.
    Side side(int from, double edge, int seconds, double level) => Side(
      from: from,
      edge: edge,
      heard: List.filled(seconds, level),
      low: List.filled(seconds, level - 6),
      mid: List.filled(seconds, level - 6),
      key: (note: 0, major: true, fit: .9, lead: .1),
      grid: Grid(
        period: .5,
        zero: from + .25,
        off: 2,
        on: 1,
        bars: 1,
        four: true,
      ),
    );
    final folder = Directory.systemTemp.createTempSync('mixes');
    addTearDown(() => folder.deleteSync(recursive: true));
    final songs = [for (final e in audio.playQueue.value.entries) e.item.song];
    final start = side(0, 0, 50, -16);
    final end = side(all.ceil() - 60, all - .4, 60, -10);
    for (final s in songs) {
      File(
        '${folder.path}/${Uri.encodeComponent(s.key)}.json',
      ).writeAsStringSync(
        jsonEncode({
          'version': 1,
          'start': start.toJson(),
          'end': end.toJson(),
        }),
      );
    }
    await audio.stop();
    await mixer.dispose();
    ear = Ear(folder: () async => folder);
    addTearDown(() => ear = null);
    audio = Playback(
      createPlayer: () => usual,
      createMixer: () => mixer = MixPlayer(fade: 3, ear: ear)..setVolume(0),
    )..mixes = true;
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => mixer.mixer.change?.kind == ChangeKind.blend);
    final c = mixer.mixer.change!;
    expect(((c.end - end.from - .25) / 2) % 1, closeTo(0, 1e-6));
    expect(((c.start - .25) / 2) % 1, closeTo(0, 1e-6));
    expect(mixer.mixer.on!.cue.gain, lessThan(1));
    await audio.seek(sec(c.from - 4));
    await until(() => mixer.mixer.changing);
    expect(mixer.mixer.change!.kind, ChangeKind.blend);
    await until(
      () => audio.playQueue.value.current!.item.song.title == '2',
      25,
    );
    expect(at(), closeTo(c.into, .3));
    expect(mixer.mixer.notes, isEmpty);
    await wait(3500);
    final before = at();
    await wait(1000);
    expect(at() - before, closeTo(1, .15));
  });

  play('songs mix while they still arrive', () async {
    await audio.playAll([
      song(1, 'surf.mp3', speed: 900e3),
      song(2, 'rain.m4a', speed: 900e3),
    ]);
    await until(() => !audio.loading.value);
    await until(() => audio.loaded.value == 1);
    await wait(700);
    await audio.seek(sec(length() - 7));
    await until(() => audio.playQueue.value.current!.item.song.title == '2');
    expect(mixer.mixer.notes, isEmpty);
    expect(at(), closeTo(3, .3));
  });

  play('it can be moved while it is paused', () async {
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => !audio.loading.value);
    await audio.pause();
    await audio.seek(const Duration(seconds: 20));
    expect(at(), closeTo(20, .05));
    await wait(500);
    expect(at(), closeTo(20, .05));
    expect(audio.playbackState.value.playing, isFalse);
    unawaited(audio.play());
    await wait(1000);
    expect(at(), closeTo(21, .25));
    expect(audio.playbackState.value.playing, isTrue);
  });

  play('a jump during a change ends it', () async {
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => !audio.loading.value);
    await audio.seek(sec(length() - 5));
    await until(() => mixer.mixer.changing);
    await wait(500);
    await audio.seek(const Duration(seconds: 5));
    expect(mixer.mixer.changing, isFalse);
    expect(audio.playQueue.value.current!.item.song.title, '1');
    expect(at(), closeTo(5.1, .2));
    expect(SoLoud.instance.activeSounds, hasLength(1));
    // Into the coloured part: this song plays to its end first.
    await audio.seek(sec(length() - 2));
    await wait(300);
    expect(audio.mix.value, isNull);
    await until(() => audio.playQueue.value.current!.item.song.title == '2');
    expect(at(), lessThan(.5));
  });

  play('the next song can be taken out during the change', () async {
    await audio.playAll([
      song(1, 'surf.mp3'),
      song(2, 'rain.m4a'),
      song(3, 'surf.mp3'),
    ]);
    await until(() => !audio.loading.value);
    await audio.seek(sec(length() - 5));
    await until(() => mixer.mixer.changing);
    await audio.removeEntry(audio.playQueue.value.upNext!.id);
    await until(() => !mixer.mixer.changing);
    expect(audio.playQueue.value.current!.item.song.title, '1');
    await until(() => audio.playQueue.value.current!.item.song.title == '3');
  });

  play('the last song ends, and can start again', () async {
    await audio.playAll([song(1, 'surf.mp3')]);
    await until(() => !audio.loading.value);
    await audio.seek(sec(length() - 1));
    await until(() => mixer.processingState == ProcessingState.completed);
    await until(() => !audio.playbackState.value.playing);
    unawaited(audio.play());
    await wait(900);
    expect(at(), closeTo(.8, .4));
  });

  play('buttons pressed at bad moments', () async {
    final random = Random(3);
    await audio.playAll([
      for (var i = 0; i < 40; i++)
        song(i + 1, i.isEven ? 'surf.mp3' : 'rain.m4a'),
    ]);
    await until(() => !audio.loading.value);
    final watch = Stopwatch()..start();
    while (watch.elapsed.inSeconds < 25) {
      final what = random.nextInt(6);
      unawaited(switch (what) {
        0 => audio.skipToNext(),
        1 => audio.pause(),
        2 => audio.play(),
        3 => audio.skipToPrevious(),
        _ => audio.seek(sec(length() - random.nextDouble() * 8)),
      });
      await wait(random.nextInt(4) == 0 ? 5 : random.nextInt(1500));
      if (mixer.mixer.on == null) await until(() => mixer.mixer.on != null);
      expect(SoLoud.instance.activeSounds.length, lessThan(4));
    }
    unawaited(audio.play());
    await audio.seek(const Duration(seconds: 10));
    await wait(1500);
    expect(at(), closeTo(11.4, .4));
    expect(SoLoud.instance.activeSounds, hasLength(1));
    expect(audio.error.value, isNull);
  });

  play('another speed brings the usual player', () async {
    await audio.playAll([song(1, 'surf.mp3'), song(2, 'rain.m4a')]);
    await until(() => !audio.loading.value);
    await audio.seek(const Duration(seconds: 9));
    await audio.setSpeed(1.5);
    await until(() => usual.playing);
    expect(usual.position.inSeconds, 9);
    expect(audio.mix.value, isNull);
  });

  play('a song the mixer can not play goes to the usual player', () async {
    final bad = File('${Directory.systemTemp.path}/gramix-not-a-song.mp3')
      ..writeAsBytesSync(List.filled(5000, 7));
    addTearDown(bad.deleteSync);
    await audio.playAll([
      (
        song: song(1, 'surf.mp3').song,
        open: () => _Coming(Uint8List(5000), bad.path, double.infinity),
        cover: null,
      ),
    ]);
    await until(() => usual.playing);
    expect(audio.error.value, isNull);
  });
}

/// A file that arrives at [speed] bytes in a second.
class _Coming implements RemoteBytes {
  _Coming(this.data, this.path, this.speed) {
    if (complete) loaded.value = 1;
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      loaded.value = min(1, _here / length);
    });
  }
  final Uint8List data;
  final String path;
  final double speed;
  final _since = Stopwatch()..start();
  late final Timer _timer;
  int get _here => speed.isInfinite
      ? length
      : min(length, (_since.elapsedMilliseconds / 1000 * speed).round());

  @override
  final ValueNotifier<double> loaded = ValueNotifier(0);
  @override
  int get length => data.length;
  @override
  String get mime => 'audio/mpeg';
  @override
  bool get complete => _here == length;
  @override
  bool get stalled => false;
  @override
  set priority(int value) {}
  @override
  Future<String?> completePath() async => speed.isInfinite ? path : null;
  @override
  Future<int> here(int start) async => max(0, _here - start);
  @override
  Future<void> prefetch({int bytes = 0}) async {}
  @override
  Future<void> cancel() async => _timer.cancel();
  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    while (_here < end) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (!current()) throw StateError('nobody waits');
    }
    return Uint8List.sublistView(data, start, end);
  }
}
