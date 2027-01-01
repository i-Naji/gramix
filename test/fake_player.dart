import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/remote_bytes.dart';
import 'package:just_audio/just_audio.dart';

/// A player that only writes down what it is told.
class ControlledPlayer extends Fake implements AudioPlayer {
  final log = <String>[];
  final sources = <AudioSource>[];
  final _errors = StreamController<PlayerException>.broadcast();
  // just_audio sends these synchronously too.
  final _events = StreamController<PlaybackEvent>.broadcast(sync: true);
  final _ticks = StreamController<Duration>.broadcast();
  final _indexes = StreamController<int?>.broadcast();

  /// Answers for the next loads. Without one, a load succeeds at once.
  List<Completer<Duration?>> loads = [];
  bool disposed = false;
  int index = 0;

  @override
  bool get playing => _playing;
  bool _playing = false;
  final _plays = StreamController<bool>.broadcast();
  set playing(bool value) {
    if (value == _playing) return;
    _playing = value;
    _plays.add(value);
  }

  @override
  Stream<bool> get playingStream async* {
    yield _playing;
    yield* _plays.stream;
  }

  @override
  ProcessingState processingState = ProcessingState.idle;
  @override
  Duration position = Duration.zero;
  @override
  Duration? duration;

  /// Where it really is, once it played past a length it guessed too short.
  Duration? beyond;
  @override
  PlaybackEvent get playbackEvent => PlaybackEvent(
    processingState: processingState,
    updatePosition: beyond ?? position,
    updateTime: DateTime.now(),
    duration: duration,
    currentIndex: index,
  );
  @override
  Duration get bufferedPosition => position;
  @override
  double speed = 1;
  @override
  Future<void> setSpeed(double value) async => speed = value;
  @override
  double volume = 1;
  @override
  Future<void> setVolume(double value) async => volume = value;
  @override
  int? get currentIndex => index;
  @override
  Stream<PlaybackEvent> get playbackEventStream => _events.stream;
  @override
  Stream<PlayerException> get errorStream => _errors.stream;
  @override
  Stream<int?> get currentIndexStream => _indexes.stream;
  @override
  Stream<PlayerState> get playerStateStream =>
      _events.stream.map((_) => PlayerState(playing, processingState));
  @override
  Stream<Duration> get positionStream => _ticks.stream;

  List<String> get names => [for (final s in sources) nameOf(s)];
  int count(String call) => log.where((e) => e.startsWith(call)).length;

  void emit([ProcessingState? state]) {
    processingState = state ?? processingState;
    _events.add(
      PlaybackEvent(
        processingState: processingState,
        currentIndex: index,
        duration: duration,
      ),
    );
  }

  /// The current song ends and the player moves on by itself.
  void runOn() {
    index++;
    position = Duration.zero;
    _indexes.add(index);
    emit();
  }

  void tick() => _ticks.add(position);

  void fail({int? at}) {
    if (at == index) emit(ProcessingState.idle);
    _errors.add(PlayerException(1, 'broken', at));
  }

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    sources
      ..clear()
      ..addAll(audioSources);
    index = initialIndex ?? 0;
    position = initialPosition ?? Duration.zero;
    log.add('set ${names.join(',')} at ${position.inSeconds}');
    processingState = ProcessingState.loading;
    if (loads.isNotEmpty) await loads.removeAt(0).future;
    processingState = ProcessingState.ready;
    return duration;
  }

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {
    sources.add(audioSource);
    log.add('add ${nameOf(audioSource)}');
  }

  @override
  Future<void> removeAudioSourceRange(int start, int end) async {
    sources.removeRange(start, end);
    log.add('remove $start-$end');
  }

  Completer<void>? seeking;

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    log.add('seek ${position?.inSeconds} ${index ?? this.index}');
    await seeking?.future;
    this.position = position ?? Duration.zero;
    if (processingState == ProcessingState.completed) {
      processingState = ProcessingState.ready;
    }
    if (index != null && index != this.index) {
      this.index = index;
      _indexes.add(index);
    }
  }

  @override
  Future<void> play() async {
    log.add('play');
    // just_audio says nothing then.
    if (playing) return;
    playing = true;
    emit();
  }

  @override
  Future<void> pause() async {
    log.add('pause');
    playing = false;
    emit();
  }

  @override
  Future<void> stop() async {
    log.add('stop');
    playing = false;
    processingState = ProcessingState.idle;
  }

  @override
  Future<void> dispose() async => disposed = true;
}

String nameOf(AudioSource source) =>
    (source as UriAudioSource).uri.pathSegments.last;

/// With [onDisk] it is a finished file.
class FakeBytes implements RemoteBytes {
  FakeBytes(this.name, {this.onDisk = true});
  final String name;
  final bool onDisk;
  Object? failure;
  int prefetches = 0, asked = 0;
  bool closed = false;
  @override
  int priority = 32;
  @override
  bool stalled = true;
  @override
  final ValueNotifier<double> loaded = ValueNotifier(0);
  @override
  int get length => 100;
  @override
  String get mime => 'audio/mpeg';
  @override
  bool complete = false;
  @override
  Future<String?> completePath() async => onDisk ? '/music/$name' : null;
  @override
  Future<int> here(int start) async => length - start;
  @override
  Future<void> prefetch({int bytes = 1024 * 1024}) async {
    prefetches++;
    asked = bytes;
  }

  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    if (failure != null) throw failure!;
    return Uint8List(end - start);
  }

  @override
  Future<void> cancel() async => closed = true;
}

/// Makes songs and remembers the bytes each one opened.
class Shelf {
  final opened = <FakeBytes>[];
  bool onDisk = true;

  final covers = <String, Completer<Uri?>>{};

  final stuck = <String>{};

  final gone = <String>{};

  FakeBytes last(String name) => opened.lastWhere((b) => b.name == name);

  Playable song(String name) => (
    song: Song(
      messageId: name.codeUnitAt(0),
      size: 100,
      duration: 200,
      title: name,
      artist: 'Artist',
      mime: 'audio/mpeg',
    ),
    open: () {
      if (gone.contains(name)) throw const SongGone();
      if (stuck.contains(name)) return Completer<FakeBytes>().future;
      final bytes = FakeBytes(name, onDisk: onDisk);
      opened.add(bytes);
      return bytes;
    },
    cover: () => (covers[name] = Completer<Uri?>()).future,
  );

  List<Playable> songs(String names) => [
    for (final name in names.split('')) song(name),
  ];
}
