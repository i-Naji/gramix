import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/mix.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/analysis.dart';
import 'package:gramix/playback/mixing/change.dart';
import 'package:gramix/playback/mixing/ear.dart';
import 'package:gramix/playback/mixing/mixer.dart';
import 'package:gramix/playback/mixing/planner.dart';
import 'package:gramix/playback/mixing/rules.dart';
import 'package:gramix/playback/mixing/track.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/playback/remote_bytes.dart';
import 'package:just_audio/just_audio.dart';

/// A song for a [MixPlayer]. With [path] all of it is on the phone.
class MixSource extends ProgressiveAudioSource {
  MixSource(this.song, this.bytes, {this.path, this.onError})
    : super(
        path == null ? Uri(scheme: 'song', path: song.key) : Uri.file(path),
      );
  final Song song;
  final SongBytes bytes;
  final String? path;

  /// Told when the bytes don't come.
  final void Function(Object error)? onError;

  late final cue = Cue(
    (from, stop) => path == null
        ? StreamTrack.open(_Arriving(this), from, stop)
        : FileTrack.open(path!),
  );

  late final ByteSource _quiet = _Arriving(this, quiet: true);
}

/// The bytes of a song for the mixer, which wants whole parts.
class _Arriving implements ByteSource {
  _Arriving(this._source, {this.quiet = false});
  final MixSource _source;

  /// Nobody waits for this reader, so its errors don't matter.
  final bool quiet;

  @override
  int get length => _source.bytes.length;

  @override
  Future<int> here(int offset) async => switch (_source.bytes) {
    final RemoteBytes b => await b.here(offset),
    _ => max(0, length - offset),
  };

  @override
  Future<Uint8List> read(int offset, int length, [Stop? stop]) async {
    final out = BytesBuilder(copy: false), end = offset + length;
    try {
      while (out.length < length) {
        final part = await _source.bytes.read(
          offset + out.length,
          end,
          () => !(stop?.on ?? false),
        );
        if (part.isEmpty) throw const FormatException('the song ends early');
        out.add(part);
      }
    } catch (error) {
      if (stop?.on ?? false) throw const Stopped();
      if (error is! FormatException && !quiet) _source.onError?.call(error);
      rethrow;
    }
    return out.takeBytes();
  }
}

/// Plays like [AudioPlayer], but the songs go over into each other. It can
/// only do what the queue needs, with [MixSource]s and at normal speed.
class MixPlayer implements AudioPlayer {
  MixPlayer({Future<AudioSession> Function()? session, this.ear, this.fade = 6})
    : _session = session ?? (() => AudioSession.instance) {
    _mixer = Mixer(
      next: () =>
          _index + 1 < _sources.length ? _sources[_index + 1].cue : null,
      plan: _plan,
      onNext: (_) {
        _index++;
        _indexes.add(_index);
        _emit();
      },
      onEnd: () => _emit(ProcessingState.completed),
      onWaiting: (on) =>
          _emit(on ? ProcessingState.buffering : ProcessingState.ready),
    );
    unawaited(_follow());
    if (ear != null) {
      _listening = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _listen().ignore(),
      );
    }
  }

  final Future<AudioSession> Function() _session;

  /// Listens to the songs, so that their beats can be mixed. Without it all of
  /// them only fade.
  final Ear? ear;

  /// How many seconds two songs sound together that only fade.
  final double fade;
  late final Mixer _mixer;
  Mixer get mixer => _mixer;

  final _sources = <MixSource>[];
  int _index = 0;
  final _events = StreamController<PlaybackEvent>.broadcast(sync: true);
  final _indexes = StreamController<int?>.broadcast();
  final _plays = StreamController<bool>.broadcast();
  final _ticks = StreamController<Duration>.broadcast();
  final _errors = StreamController<PlayerException>.broadcast();
  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _tick;
  bool _gone = false;

  /// A call or another app paused it, so it goes on by itself.
  bool _cut = false;

  /// Where a jump goes, until the sound is there.
  Duration? _target;

  Change _plan(Voice now, Cue next) {
    final seconds = now.track.seconds;
    final a = _sources[_index].song, b = _sources[_index + 1].song;
    if (!goTogether(a, b)) return Change.join(seconds);
    return _heard(a, b, seconds) ??
        Change.fade(seconds, length: min(fade, seconds / 4));
  }

  /// The last plan, and what it was made from.
  Change? _best;
  (String, String, int, double)? _from;

  /// The plan for two songs that were listened to.
  Change? _heard(Song a, Song b, double seconds) {
    final ear = this.ear;
    if (ear == null) return null;
    final from = (a.key, b.key, ear.version, seconds);
    // It stays as it is once the next song was opened for it.
    final same = _from?.$1 == a.key && _from?.$2 == b.key;
    if (from == _from || same && _mixer.preparing) return _best;
    _from = from;
    _best = null;
    final x = ear[a.key], y = ear[b.key];
    if (x?.end case final end?) {
      if (y?.start case final start?) {
        final c = planOf(
          (side: end, loudness: x!.loudness!),
          (side: start, loudness: y!.loudness!),
        );
        // Most of a song should be heard.
        if (c.from > seconds / 2 && c.end < seconds + 2) _best = c;
      }
    }
    return _best;
  }

  Timer? _listening;

  /// Listens to the songs that are mixed next, as soon as they are here.
  Future<void> _listen() async {
    final ear = this.ear, i = _index;
    if (ear == null || i >= _sources.length || !_playing) return;
    final now = _sources[i];
    final next = i + 1 < _sources.length ? _sources[i + 1] : null;
    var news = false;
    for (final (source, first) in [
      (now, true),
      (now, false),
      if (next != null) (next, true),
    ]) {
      final bytes = source._quiet;
      // Not before the start is here, as nothing should be asked for.
      if (source.path == null &&
          await bytes.here(0) < min(1 << 16, bytes.length)) {
        continue;
      }
      if (await ear.hear(source.song.key, bytes, first: first)) news = true;
      if (_gone) return;
      if (ear[source.song.key]?.loudness case final loudness?) {
        source.cue.gain = gainOf(loudness);
      }
    }
    if (news) _emit();
  }

  /// How the current song is mixed with the ones around it.
  Mix? get mix {
    final v = _mixer.on, c = _mixer.change;
    if (v == null) return null;
    final joins = c == null || c.kind == ChangeKind.join;
    if (joins && v.from == 0 && v.into == 0) return null;
    // Exact enough to be seen, and calm while a length is still a guess.
    Duration at(double s) => Duration(milliseconds: (s * 10).round() * 100);
    return Mix(
      from: at(v.from),
      to: at(joins ? v.track.seconds : c.end),
      into: at(v.into),
      out: joins ? null : at(c.from),
    );
  }

  Future<void> _follow() async {
    final AudioSession session;
    try {
      session = await _session();
    } catch (_) {
      return;
    }
    if (_gone) return;
    _subscriptions
      ..add(session.becomingNoisyEventStream.listen((_) => pause()))
      ..add(session.interruptionEventStream.listen(_onInterruption));
  }

  void _onInterruption(AudioInterruptionEvent event) {
    // Android makes us softer by itself.
    if (event.type == AudioInterruptionType.duck) return;
    if (event.begin) {
      if (!playing) return;
      unawaited(pause());
      _cut = true;
    } else {
      if (_cut && event.type == AudioInterruptionType.pause) unawaited(play());
      _cut = false;
    }
  }

  void _emit([ProcessingState? state]) {
    if (_gone) return;
    processingState = state ?? processingState;
    _events.add(playbackEvent);
  }

  // What it says

  @override
  bool get playing => _playing;
  bool _playing = false;
  void _set(bool on) {
    if (on == _playing) return;
    _playing = on;
    _tick?.cancel();
    if (on) {
      _tick = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _ticks.add(position),
      );
    }
    _plays.add(on);
    _emit();
  }

  @override
  Stream<bool> get playingStream async* {
    yield _playing;
    yield* _plays.stream;
  }

  @override
  ProcessingState processingState = ProcessingState.idle;

  @override
  Duration get position {
    final place = _target ?? _time(max(0, _mixer.place));
    final all = duration;
    return all != null && place > all ? all : place;
  }

  @override
  Duration? get duration {
    final seconds = _mixer.on?.track.seconds;
    return seconds == null ? null : _time(seconds);
  }

  static Duration _time(double s) => Duration(microseconds: (s * 1e6).round());

  @override
  Duration get bufferedPosition {
    final covered = _mixer.on?.track.covered ?? 0, all = duration;
    if (all == null) return position;
    return covered.isInfinite || _time(covered) > all ? all : _time(covered);
  }

  @override
  PlaybackEvent get playbackEvent => PlaybackEvent(
    processingState: processingState,
    updatePosition: position,
    updateTime: DateTime.now(),
    bufferedPosition: bufferedPosition,
    duration: duration,
    currentIndex: currentIndex,
  );

  @override
  int? get currentIndex => _sources.isEmpty ? null : _index;
  @override
  double get speed => 1;
  @override
  Stream<PlaybackEvent> get playbackEventStream => _events.stream;
  @override
  Stream<int?> get currentIndexStream => _indexes.stream;
  @override
  Stream<PlayerException> get errorStream => _errors.stream;
  @override
  Stream<Duration> get positionStream => _ticks.stream;

  // What it is told

  /// Another speed needs another player.
  @override
  Future<void> setSpeed(double speed) async {}

  @override
  double get volume => _volume;
  double _volume = 1;
  @override
  Future<void> setVolume(double volume) => _mixer.setVolume(_volume = volume);

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    _sources
      ..clear()
      ..addAll(audioSources.cast());
    _index = initialIndex ?? 0;
    return await _load(initialPosition ?? Duration.zero) ? duration : null;
  }

  /// Opens the current song. False if another command came first.
  Future<bool> _load(Duration at) async {
    _target = at;
    _emit(ProcessingState.loading);
    var ok = false;
    try {
      ok = await _mixer.play(
        _sources[_index].cue,
        from: at.inMicroseconds / 1e6,
      );
      return ok;
    } finally {
      if (ok) {
        _target = null;
        await _mixer.setVolume(_volume);
        _emit(ProcessingState.ready);
      }
    }
  }

  @override
  Future<void> addAudioSource(AudioSource audioSource) async =>
      _sources.add(audioSource as MixSource);

  @override
  Future<void> removeAudioSourceRange(int start, int end) async {
    final old = _sources.sublist(start, end);
    _sources.removeRange(start, end);
    for (final source in old) {
      await _mixer.drop(source.cue);
    }
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    final to = position ?? Duration.zero;
    if (index != null && index != _index) {
      _index = index;
      _indexes.add(index);
      await _load(to);
      return;
    }
    if (_mixer.on == null) return;
    _target = to;
    _emit(ProcessingState.buffering);
    _ticks.add(to);
    try {
      // A later jump says itself when it is there.
      if (!await _mixer.seek(to.inMicroseconds / 1e6)) return;
    } on FormatException catch (e) {
      _target = null;
      _errors.add(PlayerException(0, e.message, _index));
      return;
    }
    _target = null;
    _emit(ProcessingState.ready);
    _ticks.add(this.position);
  }

  @override
  Future<void> play() async {
    _cut = false;
    if (_playing) return;
    _set(true);
    var free = true;
    try {
      free = await (await _session()).setActive(true);
    } catch (_) {
      // No phone around, as in tests.
    }
    if (!_playing) return;
    free ? await _mixer.resume() : _set(false);
  }

  @override
  Future<void> pause() async {
    _cut = false;
    _set(false);
    await _mixer.pause();
  }

  @override
  Future<void> stop() async {
    _cut = false;
    _set(false);
    _target = null;
    _emit(ProcessingState.idle);
    await _mixer.stop();
  }

  @override
  Future<void> dispose() async {
    _gone = true;
    _playing = false;
    _tick?.cancel();
    _listening?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _mixer.stop();
    for (final s in [_events, _indexes, _plays, _ticks, _errors]) {
      unawaited(s.close());
    }
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
