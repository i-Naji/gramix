import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';
import 'package:gramix/playback/mix.dart';
import 'package:gramix/playback/mixing/ear.dart';
import 'package:gramix/playback/mixing/mix_player.dart';
import 'package:gramix/playback/mixing/track.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/playback/remote_bytes.dart';
import 'package:just_audio/just_audio.dart';

final playbackProvider = Provider<Playback>(
  (_) => throw StateError('Audio service did not start'),
);

/// A song and how to get its bytes.
typedef Playable = ({
  Song song,
  FutureOr<SongBytes> Function() open,
  Future<Uri?> Function()? cover,
});

/// More songs of a list, from after a song on.
typedef SongSource =
    Future<List<Playable>> Function(
      Song after, {
      required bool shuffled,
      required bool backwards,
    });

/// The list the queue came from, and how far into it we are.
typedef Origin = ({SongList list, Song? end, Song? here, bool backwards});

/// One song inside the native player.
/// Reads the whole file to know its length and where each second is. Without
/// this the players guess both in many MP3s.
const _exact = ProgressiveAudioSourceOptions(
  androidExtractorOptions: AndroidExtractorOptions(
    mp3Flags: AndroidExtractorOptions.flagMp3EnableIndexSeeking,
  ),
  darwinAssetOptions: DarwinAssetOptions(preferPreciseDurationAndTiming: true),
);

class _Part {
  _Part(
    this.id,
    this.bytes,
    this.source, {
    this.server,
    this.uri,
    this.arrives = false,
  });
  final int id;
  final SongBytes bytes;
  final AudioSource source;
  final RangeServer? server;
  final Uri? uri;

  /// Played while it is still downloaded.
  final bool arrives;

  Object? _failure;
  set failure(Object? value) => _failure = value;

  Object? get failure =>
      _failure is Stalled && !(remote?.stalled ?? true) ? null : _failure;
  bool prefetched = false;

  /// Another song was chosen, but this one plays until that is loaded.
  bool left = false;

  bool searched = false;

  RemoteBytes? get remote => switch (bytes) {
    final RemoteBytes b when arrives => b,
    _ => null,
  };

  /// Whether the player only guesses the length and the place in the song.
  bool get guessed =>
      const {'audio/mpeg', 'audio/mp3'}.contains(bytes.mime) &&
      source is! MixSource &&
      (source as ProgressiveAudioSource).options == null;

  /// Stops the download for a song that comes now. What is decoded already
  /// still plays. The other player gets its bytes from the server, so there it
  /// only gets slower.
  void leave() {
    if (source is MixSource) {
      unawaited(bytes.cancel());
    } else {
      remote?.priority = 1;
    }
  }

  Future<void> release() async {
    if (uri != null) await server!.remove(uri!);
    await bytes.cancel();
  }
}

/// A player that was closed, with everything to bring it back.
typedef Closed = ({
  PlayQueue<Playable> queue,
  SongSource? source,
  SongList? list,
  Song? end,
  Song? here,
  bool backwards,
  Set<String> heard,
  Set<String> given,
  Duration place,
  Uri? cover,
  int owner,
  int start,
});

/// Plays the queue. The player holds the current song and the next one.
class Playback extends BaseAudioHandler {
  Playback({
    AudioPlayer Function()? createPlayer,
    AudioPlayer Function()? createMixer,
    Future<RangeServer> Function()? openServer,
    this.retry = const Duration(seconds: 2),
    this.giveUp = const Duration(minutes: 10),
  }) : _createPlayer = createPlayer ?? _newPlayer,
       _createMixer = createMixer ?? _mixPlayer,
       _openServer = openServer ?? RangeServer.open {
    _queue.addListener(_refill);
  }

  /// How long to wait before a lost connection is tried again. It doubles.
  final Duration retry;

  /// Music that starts again much later would only be a surprise.
  final Duration giveUp;

  static AudioPlayer _newPlayer() => AudioPlayer(
    audioLoadConfiguration: const AudioLoadConfiguration(
      darwinLoadControl: DarwinLoadControl(
        // Without this, a song that runs out of data stays silent.
        automaticallyWaitsToMinimizeStalling: true,
        preferredForwardBufferDuration: Duration(seconds: 4),
      ),
    ),
  );

  static const _maxFailures = 3;

  /// With fewer songs than this ahead, ask the list for more.
  static const _low = 20;

  /// How many played songs stay in the queue.
  static const _keep = 200;

  static final _shuffleButton = MediaControl.custom(
    androidIcon: 'drawable/ic_shuffle',
    label: 'Turn shuffle on',
    name: 'shuffle',
  );
  static final _shuffleOffButton = MediaControl.custom(
    androidIcon: 'drawable/ic_shuffle_on',
    label: 'Turn shuffle off',
    name: 'shuffle',
  );
  static final _repeatButtons = {
    for (final (repeat, icon, label) in const [
      (Repeat.off, 'ic_repeat', 'Repeat all'),
      (Repeat.all, 'ic_repeat_on', 'Repeat one'),
      (Repeat.one, 'ic_repeat_one', 'Turn repeat off'),
    ])
      repeat: MediaControl.custom(
        androidIcon: 'drawable/$icon',
        label: label,
        name: 'repeat',
      ),
  };

  final AudioPlayer Function() _createPlayer, _createMixer;

  /// It remembers what it heard when the player changes.
  static final _ear = Ear();
  static AudioPlayer _mixPlayer() => MixPlayer(ear: _ear);
  final Future<RangeServer> Function() _openServer;
  AudioPlayer? _player;
  List<StreamSubscription<Object?>> _reports = [];
  RangeServer? _server;

  bool _busy = false;

  /// The last song plays on muted, so the phone doesn't put us to sleep.
  bool _hushed = false;

  void _hush(bool on) {
    if (on == _hushed) return;
    _hushed = on;
    _player?.setVolume(on ? 0 : 1).ignore();
  }

  AudioPlayer? get currentPlayer => _player;
  AudioPlayer get player =>
      _player ??= _start(_mixing ? _createMixer() : _createPlayer());

  /// Whether the player is the one that mixes songs.
  bool _mixing = false;

  /// Whether songs should go over into each other. A change waits for the
  /// next song.
  bool get mixes => _mixes;
  bool _mixes = false;
  set mixes(bool on) {
    if (on == _mixes) return;
    _mixes = on;
    _lineUp();
  }

  /// Songs that only the usual player can play.
  final _unmixable = <String>{};

  bool _canMix(Song song) =>
      _mixes &&
      (speedOf?.call(song) ?? usualSpeed) == 1 &&
      !_unmixable.contains(song.key);

  ValueListenable<PlayQueue<Playable>> get playQueue => _queue;
  final _queue = ValueNotifier(PlayQueue<Playable>.empty());
  ValueListenable<bool> get loading => _loading;
  final _loading = ValueNotifier(false);
  ValueListenable<String?> get error => _error;
  final _error = ValueNotifier<String?>(null);

  /// The load was stopped by hand.
  ValueListenable<bool> get cancelled => _cancelled;
  final _cancelled = ValueNotifier(false);

  ValueListenable<double> get loaded => _loaded;
  final _loaded = ValueNotifier(0.0);

  /// The current position, a few times per second while it plays.
  Stream<Duration> get positions => _positions.stream;
  final _positions = StreamController<Duration>.broadcast();
  Duration get position => _scrub ?? _position;

  Duration get place => _position;

  /// Shown instead of the position while the user drags.
  Duration? _scrub;
  void scrub(Duration? to) {
    _scrub = to;
    _positions.add(position);
  }

  /// How the current song is mixed with the ones around it. Null if it is
  /// heard as a whole.
  final mix = ValueNotifier<Mix?>(null);

  ValueListenable<double> get speed => _speed;
  final _speed = ValueNotifier(1.0);

  /// The speed that was chosen for the chat of a song.
  double? Function(Song song)? speedOf;

  double get usualSpeed => _usual.value;
  set usualSpeed(double speed) => _usual.value = speed;
  ValueListenable<double> get usual => _usual;
  final _usual = ValueNotifier(1.0);

  List<_Part> _parts = [];
  int _at = 0;

  /// Grows with every load and stop, so late answers can be ignored.
  int _epoch = 0;

  /// Frees a load the native player never answers.
  Completer<void>? _pending;

  Future<void> _edits = Future.value();

  bool _wantPlay = false;

  bool _shown = false;

  Future<Uri?> Function(Song song, String path)? sharpCover;

  String? _sharp;

  Duration? _jump;

  /// Where to load the current song again. Null while the player has it.
  Duration? _resumeAt;
  int _failures = 0;
  int? _handling;

  int? _opening;

  /// A next song the player refused. It is tried again on its turn.
  int? _refused;
  VoidCallback? _unfollow;

  int? _skipping;

  /// Skips that follow each other faster than this are on the way to a song.
  static const _quick = Duration(milliseconds: 1500);
  static const _rest = Duration(milliseconds: 600);
  final _sinceSkip = Stopwatch();

  _Part? get _part => _at < _parts.length ? _parts[_at] : null;
  _Part? get _next => _at + 1 < _parts.length ? _parts[_at + 1] : null;

  AudioPlayer _start(AudioPlayer player) {
    if (_speed.value != 1) player.setSpeed(_speed.value).ignore();
    _reports = [
      player.currentIndexStream.listen(_onIndex),
      player.playbackEventStream.listen(_onEvent, onError: _onError),
      player.errorStream.listen(_onError),
      // The player also pauses by itself, for calls and unplugged headphones.
      player.playingStream.skip(1).listen((now) {
        if (now != player.playing) return;
        if (now && _resumeAt != null && !_loading.value) {
          // The end of a call can resume a player that we gave up on.
          return unawaited(player.pause());
        }
        if (_loading.value) {
          if (!_hushed) return;
          _wantPlay = now;
          return _publish();
        }
        _wantPlay = now;
      }),
      player.positionStream.listen((_) => _onTick()),
    ];
    return player;
  }

  /// A stuck load can block just_audio forever, so start a new player.
  void _abandonPlayer() {
    final old = _player;
    final parts = _parts;
    for (final report in _reports) {
      unawaited(report.cancel());
    }
    _player = null;
    _parts = [];
    _at = 0;
    _busy = _hushed = false;
    unawaited(
      _inOrder(
        () => Future.wait([
          ?old?.dispose(),
          for (final part in parts) part.release(),
        ]),
      ),
    );
  }

  /// The mixer would go on asking for the song.
  void _giveUpLoad() {
    if (_mixing && _busy) _abandonPlayer();
  }

  // Queue

  /// Null when the queue is not part of a longer list.
  SongSource? _source;

  SongList? _named;

  Song? _end;
  bool _backwards = false, _filling = false;

  /// The last current song that was in the list.
  Song? _here;

  /// Songs a shuffled list has given us already.
  final _heard = <String>{};
  Set<String> get heard => {..._heard};

  /// Songs an ordered list has given us already.
  final _given = <String>{};

  int _starts = 0;

  /// Grows whenever the list changes, so late answers can be ignored.
  int _list = 0;

  /// Null when the list can't be found again after a restart.
  Origin? get origin => _source == null || _named == null
      ? null
      : (list: _named!, end: _end, here: _here, backwards: _backwards);

  void _follows(SongSource? source, Song? end, [SongList? named]) {
    _list++;
    _source = source;
    _named = named;
    _end = end;
    _here = null;
    _backwards = _filling = false;
    _heard.clear();
    _given.clear();
  }

  void _refill() {
    final queue = _queue.value;
    if (queue.current case final now? when !now.added && !now.byHand) {
      _here = now.item.song;
    }
    if (_source == null || _filling || queue.current == null) return;
    if (queue.entries.length - queue.index > _low) return;
    unawaited(_fill(_source!));
  }

  Future<void> _fill(SongSource source) async {
    final list = _list;
    final mixed = _queue.value.shuffled;
    _filling = true;
    final old = mixed ? _heard : _given;
    var after = _end ?? _queue.value.current!.item.song;
    var ends = false;
    var more = const <Playable>[];
    for (final entry in _queue.value.entries) {
      _heard.add(entry.item.song.key);
    }
    try {
      // A shuffled answer can have only old songs, so ask a few times.
      for (var n = 0; more.isEmpty && !ends && (!mixed || n < 3); n++) {
        more = await source(after, shuffled: mixed, backwards: _backwards);
        if (list != _list) return;
        ends = more.isEmpty;
        after = more.lastOrNull?.song ?? after;
        more = [
          for (final item in more)
            if (!old.contains(item.song.key)) item,
        ];
      }
    } catch (_) {
      if (list == _list) _filling = false;
      return;
    }
    // No more questions at the end of the list.
    _filling = ends && (!mixed || (_named?.far ?? false));
    _end = after;
    if (more.isEmpty) return;
    _given.addAll([for (final item in more) item.song.key]);
    final queue = _queue.value;
    // Repeat all needs the played songs.
    final kept = queue.repeat == Repeat.all ? queue : queue.trim(_keep);
    _edit(kept.addAll(more));
  }

  /// Loads what follows the current song again, in the order of the list.
  Future<void> _reorder() async {
    final source = _source!, now = _queue.value.current;
    if (now == null) return;
    final from = _here ?? now.item.song;
    final list = ++_list;
    _filling = true;
    List<Playable> next;
    try {
      next = await source(from, shuffled: false, backwards: _backwards);
    } catch (_) {
      if (list == _list) _filling = false;
      return;
    }
    if (list != _list || _queue.value.current == null) return;
    if (_queue.value.current!.id != now.id) return _reorder();
    _end = next.lastOrNull?.song;
    _filling = next.isEmpty;
    next = [
      for (final item in next)
        if (item.song.key != now.item.song.key && item.song.key != from.key)
          item,
    ];
    _given
      ..clear()
      ..add(from.key)
      ..addAll([for (final item in next) item.song.key]);
    _edit(_queue.value.goOnWith(next));
  }

  Future<void> reverse() async {
    if (_source == null) return _edit(_queue.value.reversed());
    _backwards = !_backwards;
    await _reorder();
  }

  /// [source] has more of the list, if [items] are only a part of it.
  Future<void> playAll(
    List<Playable> items, {
    int start = 0,
    bool shuffle = false,
    SongSource? source,
    SongList? list,
  }) async {
    if (items.isEmpty) return;
    _failures = 0;
    _starts++;
    // The numbers of the songs begin again in a new queue.
    _dropAhead();
    _follows(source, items.last.song, list);
    _given.addAll([for (final item in items) item.song.key]);
    await _open(
      PlayQueue.of(
        items,
        start: start,
        shuffle: shuffle,
      ).withWaitingOf(_queue.value).withRepeat(_queue.value.repeat),
    );
  }

  /// Shows a saved queue without loading anything.
  void restore(
    List<Playable> items, {
    required int start,
    required Duration position,
    required Repeat repeat,
    Set<int> added = const {},
    Uri? cover,
    Origin? from,
    SongSource? source,
    Set<int> byHand = const {},
    List<int>? order,
    Set<String> heard = const {},
    double speed = 1,
  }) {
    if (items.isEmpty || mediaItem.value != null) return;
    final goesOn = from != null && source != null;
    _follows(goesOn ? source : null, from?.end, from?.list);
    if (goesOn) {
      _backwards = from.backwards;
      _heard.addAll(heard);
      for (final (i, item) in items.indexed) {
        _heard.add(item.song.key);
        if (!byHand.contains(i)) _given.add(item.song.key);
      }
    }
    usualSpeed = speed;
    _resumeAt = position;
    _queue.value = PlayQueue.of(
      items,
      start: start,
      added: added,
      byHand: byHand,
      order: order,
    ).withRepeat(repeat);
    if (goesOn) _here = from.here ?? _here;
    _show(_queue.value.current!, cover: cover);
    _publish();
  }

  /// What [bringBack] needs after a [stop].
  Closed? get closed {
    if (_queue.value.current == null) return null;
    return (
      queue: _queue.value,
      source: _source,
      list: _named,
      end: _end,
      here: _here,
      backwards: _backwards,
      heard: {..._heard},
      given: {..._given},
      place: _position,
      cover: mediaItem.value?.artUri,
      owner: _owner,
      start: _starts,
    );
  }

  int _owner = 0;

  void forgetClosed() {
    _owner++;
    _ear.forget();
  }

  void bringBack(Closed old) {
    if (mediaItem.value != null || old.owner != _owner) return;
    _follows(old.source, old.end, old.list);
    _here = old.here;
    _backwards = old.backwards;
    _heard.addAll(old.heard);
    _given.addAll(old.given);
    _resumeAt = old.place;
    _queue.value = old.queue;
    _show(old.queue.current!, cover: old.cover);
    _publish();
  }

  /// Undoes a change to the queue.
  void putBack(Closed old) {
    final now = _queue.value.current;
    if (now == null || old.owner != _owner) return;
    if (old.start != _starts) return;
    if (old.queue.shuffled != _queue.value.shuffled) return;
    if (!old.queue.entries.any((e) => e.id == now.id)) return;
    final heard = {..._heard, ...old.heard};
    _follows(old.source, old.end, old.list);
    _here = old.here;
    _backwards = old.backwards;
    _heard.addAll(heard);
    _given.addAll(old.given);
    _edit(old.queue.jumpTo(now.id).withRepeat(_queue.value.repeat));
  }

  /// Pauses for a call or unplugged headphones, also during a load.
  void quiet() {
    if (_loading.value || _skipping != null) unawaited(pause());
  }

  /// Lets go of the current song's bytes, but stays on it.
  Future<void> park() async {
    if (mediaItem.value == null) return;
    _dropAhead();
    final halt = _resumeAt == null || _loading.value ? _halt(_position) : null;
    final epoch = _epoch;
    await halt;
    await _inOrder(() async {
      if (epoch != _epoch) return;
      final old = _parts;
      _parts = [];
      _at = 0;
      await Future.wait([for (final part in old) part.release()]);
    });
  }

  Future<void> cancelLoading() async {
    if (!_loading.value) return;
    final parked = park();
    _follow(null);
    _cancelled.value = true;
    await parked;
  }

  Future<void> playNext(Playable item) async => _queue.value.current == null
      ? await playAll([item])
      : _edit(_queue.value.playNext(item));

  Future<void> addLast(Playable item) async => _queue.value.current == null
      ? await playAll([item])
      : _edit(_queue.value.addLast(item));

  Future<void> removeEntry(int id) async {
    final queue = _queue.value;
    final left = queue.remove(id);
    if (queue.current?.id != id) return _edit(left);
    if (left.current == null) return stop();
    await _open(left, autoplay: _wantPlay);
  }

  Future<void> moveEntry(int from, int to, {bool? added}) async =>
      _edit(_queue.value.move(from, to, added: added));

  Future<void> clearWaiting() async => _edit(_queue.value.clearWaiting());

  Future<void> clearNext() async {
    _follows(null, null);
    _edit(_queue.value.clearNext());
  }

  Future<void> jumpTo(int id) => _go(_queue.value.jumpTo(id));

  /// Goes to a place in a song, which is added if it is not the current one.
  Future<void> playAt(Playable item, Duration at) async {
    final queue = _queue.value;
    if (queue.current?.item.song.key != item.song.key) {
      _failures = 0;
      if (queue.current == null) _follows(null, null);
      final next = queue.playNext(item);
      return _open(next.skipNext() ?? next, position: at);
    }
    final epoch = _epoch;
    _wantPlay = true;
    await seek(at);
    if (epoch != _epoch || !identical(_queue.value.current, queue.current)) {
      return;
    }
    if (!_wantPlay) return;
    if (!playbackState.value.playing) unawaited(play());
  }

  @override
  Future<void> skipToNext() async {
    final queue = _queue.value.skipNext();
    if (queue != null) await _go(queue);
  }

  @override
  Future<void> skipToPrevious() async {
    final queue = _queue.value.skipPrevious();
    if (_resumeAt == null &&
        _player?.processingState == ProcessingState.completed) {
      // The list is over, so the last song starts again.
      return play();
    }
    if (queue == null || _position > const Duration(seconds: 3)) {
      return seek(Duration.zero);
    }
    await _go(queue);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != .none;
    if (!on && _queue.value.shuffled && _source != null) return _reorder();
    if (on && _source != null) {
      _list++;
      _filling = false;
    }
    _edit(_queue.value.withShuffle(on));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async => _edit(
    _queue.value.withRepeat(switch (repeatMode) {
      .none => Repeat.off,
      .one => Repeat.one,
      .all || .group => Repeat.all,
    }),
  );

  /// The extra buttons in the Android notification.
  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    final queue = _queue.value;
    switch (name) {
      case 'shuffle':
        await setShuffleMode(queue.shuffled ? .none : .all);
      case 'repeat':
        await setRepeatMode(switch (queue.repeat) {
          Repeat.off => .all,
          Repeat.all => .one,
          Repeat.one => .none,
        });
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    final song = _queue.value.current?.item.song;
    if (song == null || speedOf?.call(song) == null) usualSpeed = speed;
    if (_mixing && speed != 1 && _loading.value) {
      // The mixer can't do that, so the other player has to load the song.
      _speed.value = speed;
      return _open(
        _queue.value,
        position: _position,
        autoplay: _wantPlay,
        keepError: true,
      );
    }
    await _changeSpeed(speed);
  }

  Future<void> _changeSpeed(double speed) async {
    _speed.value = speed;
    if (_mixing && speed != 1 && _resumeAt == null) {
      return _open(_queue.value, position: _position, autoplay: _wantPlay);
    }
    if (!_loading.value) await _player?.setSpeed(speed);
    _publish();
    _lineUp();
  }

  void _edit(PlayQueue<Playable> queue) {
    _queue.value = queue;
    _publish();
    _lineUp();
  }

  // Transport

  Duration get _position => switch (_resumeAt) {
    final at? => at,
    _ => _played,
  };

  /// just_audio stops its clock at the length of the song, which can be a
  /// guess that is too short.
  Duration get _played {
    final player = _player;
    if (player == null) return Duration.zero;
    if (!_late) return player.position;
    final last = player.playbackEvent;
    if (!player.playing) return last.updatePosition;
    final since = DateTime.now().difference(last.updateTime);
    return last.updatePosition + since * player.speed;
  }

  bool get _late =>
      _resumeAt == null &&
      (_part?.guessed ?? false) &&
      _player?.processingState == ProcessingState.ready &&
      _player!.position >= (_player!.duration ?? _player!.position * 2);

  Timer? _ticks;

  void _onTick() {
    if (_resumeAt == null && _player?.currentIndex == _at) {
      _keepUp();
      _describe();
    }
    _positions.add(position);
    _ticks?.cancel();
    _ticks = _late && _player!.playing
        ? Timer(const Duration(milliseconds: 200), () {
            if (_late && _player!.playing) _onTick();
          })
        : null;
  }

  void _describe() {
    if (_player case final MixPlayer player) mix.value = player.mix;
  }

  @override
  Future<void> play() async {
    if (mediaItem.value == null) return;
    _wantPlay = true;
    _refill();
    if (_retry != null) {
      _lostAt = DateTime.now();
      return _tryAgain();
    }
    final at = _resumeAt;
    if (at != null && !_loading.value) {
      _failures = 0;
      return _open(_queue.value, position: at);
    }
    _loading.value ? _publish() : await _startPlayer();
  }

  Future<void> _startPlayer() async {
    final epoch = _epoch;
    try {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      // It can be paused by now.
      if (epoch == _epoch && _wantPlay) await player.play();
    } catch (error) {
      if (epoch == _epoch) _onError(error);
    }
  }

  @override
  Future<void> pause() async {
    _wantPlay = false;
    if (_retry != null) return _halt(_position, _tapPlay);
    await _player?.pause();
    // A player that is quiet already doesn't report this.
    if (_loading.value) _publish();
  }

  @override
  Future<void> seek(Duration position) async {
    if (mediaItem.value == null) return;
    if (_resumeAt != null) {
      _resumeAt = position;
      if (_loading.value) _jump = position;
      _positions.add(position);
      return;
    }
    if (_mixing && _skipping != null) {
      // The mixer still has the song before this one.
      return _open(_queue.value, position: position, autoplay: _wantPlay);
    }
    if (_part case final part?
        when part.guessed && (part.remote?.complete ?? false)) {
      return _open(_queue.value, position: position, autoplay: _wantPlay);
    }
    final epoch = _epoch, song = _queue.value.current;
    try {
      await player.seek(position);
    } catch (error) {
      if (epoch != _epoch || !identical(_queue.value.current, song)) return;
      _onError(error);
    }
  }

  @override
  Future<void> rewind() => _step(const Duration(seconds: -10));
  @override
  Future<void> fastForward() => _step(const Duration(seconds: 10));

  Future<void> _step(Duration by) async {
    final length = mediaItem.value?.duration ?? Duration.zero;
    final end = length - const Duration(seconds: 1);
    final to = _position + by;
    if (end <= Duration.zero) return;
    if (by > Duration.zero && _position > end) return;
    await seek(to < Duration.zero ? Duration.zero : (to > end ? end : to));
  }

  @override
  Future<void> stop() async {
    if (mediaItem.value == null) return _edits;
    final epoch = ++_epoch;
    _pending?.complete();
    _pending = null;
    _wantPlay = false;
    _shown = false;
    _resumeAt = null;
    _found();
    _follow(null);
    _follows(null, null);
    _queue.value = PlayQueue<Playable>.empty().withRepeat(_queue.value.repeat);
    _dropAhead();
    _loading.value = _cancelled.value = false;
    _error.value = null;
    mix.value = null;
    mediaItem.add(null);
    if (_busy) _abandonPlayer();
    final old = _parts;
    _parts = [];
    _at = 0;
    await _inOrder(() async {
      await Future.wait([
        for (final part in old) part.release(),
        if (epoch == _epoch && _player != null) _player!.stop(),
      ]);
    });
    if (epoch != _epoch) return;
    _hush(false);
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        controls: const [],
        updatePosition: Duration.zero,
      ),
    );
    await super.stop();
  }

  // Loading

  /// Goes to the current song of [queue], without a load if it is lined up.
  Future<void> _go(PlayQueue<Playable> queue) async {
    _failures = 0;
    final hurry = _sinceSkip.isRunning && _sinceSkip.elapsed < _quick;
    _sinceSkip
      ..reset()
      ..start();
    final next = _next;
    if (_resumeAt != null || next == null || next.id != queue.current?.id) {
      return _open(queue, hurry: hurry);
    }
    if (!(next.remote?.complete ?? true)) {
      if (next.source is MixSource) {
        // This can take long or fail, which only a load can handle.
        _parts.remove(next);
        return _open(queue, hurry: hurry, opened: next.bytes);
      }
      if (hurry) return _open(queue, hurry: hurry);
    }
    _wantPlay = true;
    final epoch = _epoch, index = _skipping = _at + 1;
    final left = _part;
    left?.leave();
    _arrive(index, queue);
    try {
      await player.seek(Duration.zero, index: index);
    } catch (error) {
      if (epoch == _epoch && index == _at) _onError(error);
      return;
    } finally {
      if (_skipping == index) _skipping = null;
    }
    unawaited(left?.release());
    if (epoch == _epoch && _wantPlay) unawaited(_startPlayer());
  }

  Future<void> _open(
    PlayQueue<Playable> queue, {
    Duration position = Duration.zero,
    bool autoplay = true,
    bool keepError = false,
    bool hurry = false,
    SongBytes? opened,
  }) async {
    final entry = queue.current;
    if (entry == null) return stop();
    final epoch = ++_epoch;
    _pending?.complete();
    final cancelled = _pending = Completer<void>();
    _wantPlay = autoplay;
    _retry?.cancel();
    _retry = null;
    if (!keepError) _found();
    _shown = true;
    _resumeAt = position;
    _skipping = _jump = null;
    _refused = null;
    _opening = null;
    _queue.value = queue;
    _tidyAhead();
    _loading.value = true;
    _cancelled.value = false;
    if (!keepError) _error.value = null;
    final shown = mediaItem.value;
    final again = shown?.id == entry.item.song.key ? shown?.artUri : null;
    _follow(null);
    if (_busy) _abandonPlayer();
    if (_player?.playing ?? false) _hush(true);
    for (final part in _parts) {
      part
        ..left = true
        ..leave();
    }
    _show(entry, cover: again);
    final mixing = _canMix(entry.item.song);
    if (mixing != _mixing && _player != null) _abandonPlayer();
    _mixing = mixing;
    _publish();
    try {
      await _edits;
      if (epoch != _epoch) return await opened?.cancel();
      if (!autoplay) await player.pause();
      if (_server != null && !await _server!.alive) await _dropServer();
      // Closed once the new song is loaded, or the player reports an error.
      var old = <_Part>[];
      void letGo() {
        for (final part in old) {
          unawaited(part.release());
        }
        old = [];
      }

      final part = await _build(
        entry,
        priority: 32,
        mixing: mixing,
        opened: opened,
        onRequest: letGo,
      );
      if (hurry && part.remote != null) {
        // Songs that are only passed by should not load.
        await Future.any([Future<void>.delayed(_rest), cancelled.future]);
      }
      if (epoch != _epoch) return await part.release();
      old = _parts;
      _parts = [part];
      _at = 0;
      _follow(part);
      final native = player;
      final from = _jump ?? position;
      _jump = null;
      _busy = true;
      if (native.speed != _speed.value) native.setSpeed(_speed.value).ignore();
      final request = native
          .setAudioSources(
            [part.source],
            initialIndex: 0,
            initialPosition: from,
          )
          .whenComplete(() {
            if (native == _player) _busy = false;
          });
      try {
        await Future.any([
          request.then<void>((_) {}),
          cancelled.future,
        ]).timeout(const Duration(seconds: 45));
      } finally {
        letGo();
      }
      if (epoch != _epoch) return;
      while (_jump != null) {
        final to = _jump;
        _jump = null;
        await Future.any([
          native.seek(to),
          cancelled.future,
        ]).timeout(const Duration(seconds: 45));
        if (epoch != _epoch) return;
      }
      _resumeAt = null;
      _loading.value = false;
      if (_lostAt != null) {
        _found();
        _error.value = null;
      }
      _hush(false);
      if (native.speed != _speed.value) native.setSpeed(_speed.value).ignore();
      if (!_wantPlay || native.playing) _publish();
      _setDuration(player.duration);
      _describe();
      _lineUp();
      _refill();
      if (_wantPlay) unawaited(_startPlayer());
    } catch (error) {
      if (epoch == _epoch) await _broken(error);
    }
  }

  Future<_Part> _build(
    QueueEntry<Playable> entry, {
    required int priority,
    required bool mixing,
    SongBytes? opened,
    void Function()? onRequest,
  }) async {
    final song = entry.item.song;
    final bytes = opened ?? _takeAhead(entry.id) ?? await entry.item.open();
    if (bytes is RemoteBytes) {
      bytes.priority = priority;
      String? path;
      try {
        path = await bytes.completePath();
      } catch (_) {
        // Streaming will report what is wrong.
      }
      if (path != null && mixing) {
        return _Part(entry.id, bytes, MixSource(song, bytes, path: path));
      }
      if (path != null) {
        // Android learns the length only at the end then.
        final blind =
            defaultTargetPlatform == TargetPlatform.android &&
            entry.item.song.duration == 0;
        final file = ProgressiveAudioSource(
          Uri.file(path),
          options: blind ? null : _exact,
        );
        return _Part(entry.id, bytes, file);
      }
    }
    late final _Part part;
    void failed(Object error) {
      part.failure = error;
      // The buffer plays to its end first.
      if (part == _part &&
          !part.left &&
          (_loading.value ||
              (_resumeAt == null &&
                  player.processingState == ProcessingState.buffering))) {
        unawaited(_broken(error));
      }
    }

    if (mixing) {
      final source = MixSource(song, bytes, onError: failed);
      return part = _Part(entry.id, bytes, source, arrives: true);
    }
    final server = _server ??= await _openServer();
    final uri = server.add(
      bytes,
      onOffset: (_) => onRequest?.call(),
      onError: failed,
    );
    return part = _Part(
      entry.id,
      bytes,
      AudioSource.uri(uri),
      server: server,
      uri: uri,
      arrives: true,
    );
  }

  Future<void> _dropServer() async {
    final old = _server;
    _server = null;
    await old?.close();
  }

  /// Keeps the next song ready inside the player.
  void _lineUp() => unawaited(_lineUpNext());

  Future<void> _lineUpNext() async {
    final epoch = _epoch;
    bool stale() => epoch != _epoch || _resumeAt != null;
    QueueEntry<Playable>? wanted() {
      final next = _queue.value.upNext;
      if (next == null || next.id == _refused) return null;
      // The other player takes over between two songs.
      return _canMix(next.item.song) == _mixing ? next : null;
    }

    _tidyAhead();
    if (stale()) return;
    if (_next?.id == wanted()?.id) return _prefetch();
    if (_next != null) {
      await _inOrder(() async {
        if (stale() || _next == null || _next!.id == wanted()?.id) return;
        final from = _at + 1;
        final old = _parts.sublist(from);
        _parts.removeRange(from, _parts.length);
        await player.removeAudioSourceRange(from, from + old.length);
        for (final part in old) {
          unawaited(part.release());
        }
      });
    }
    final want = wanted();
    if (stale() || want == null || _next != null || _opening == want.id) return;
    // Opened outside the queue of edits, as it can take long.
    _opening = want.id;
    final _Part part;
    try {
      part = await _build(want, priority: 16, mixing: _mixing);
    } catch (_) {
      // It is tried again on its turn.
      return;
    } finally {
      if (epoch == _epoch && _opening == want.id) _opening = null;
    }
    await _inOrder(() async {
      if (stale() ||
          wanted()?.id != want.id ||
          _next != null ||
          part.source is MixSource != _mixing) {
        await part.release();
        return _lineUp();
      }
      _parts.add(part);
      try {
        await player.addAudioSource(part.source);
      } catch (_) {
        _parts.remove(part);
        return part.release();
      }
      _prefetch();
    });
  }

  Future<void> _inOrder(Future<void> Function() job) => _edits = _edits
      .then((_) => job().timeout(const Duration(seconds: 10)))
      .then((_) {}, onError: (Object _) {});

  // Player events

  void _onIndex(int? index) {
    if (index == null || _resumeAt != null) return;
    if (index <= _at || index >= _parts.length) return;
    final queue = _queue.value;
    final id = _parts[index].id;
    if (queue.entries.any((e) => e.id == id)) {
      _failures = 0;
      _arrive(index, queue.jumpTo(id));
    } else {
      unawaited(_open(queue.advance() ?? queue, autoplay: _wantPlay));
    }
  }

  /// The player is at [index] now, or about to be.
  void _arrive(int index, PlayQueue<Playable> queue) {
    // The player may still hold the song before this one.
    for (var i = max(0, _at - 1); i < index - 1; i++) {
      unawaited(_parts[i].release());
    }
    _at = index;
    _queue.value = queue;
    _error.value = null;
    _show(queue.current!);
    final part = _parts[index];
    if (part.bytes case final RemoteBytes bytes) bytes.priority = 32;
    _follow(part);
    _publish();
    _lineUp();
  }

  void _onEvent(PlaybackEvent event) {
    _publish();
    if (_resumeAt != null || mediaItem.value == null) return;
    if (event.currentIndex == _at) _setDuration(event.duration);
    // just_audio is still sending this event, so don't call it from here.
    final epoch = _epoch;
    scheduleMicrotask(() {
      if (epoch == _epoch) _react();
    });
  }

  void _react() {
    if (_resumeAt != null || _skipping != null) return;
    switch (player.processingState) {
      case ProcessingState.completed:
        _finished();
      case ProcessingState.buffering when _part?.failure != null:
        unawaited(_broken(_part!.failure!));
      case ProcessingState.ready when _position.inSeconds > 0:
        _failures = 0;
      default:
    }
  }

  void _finished() {
    final queue = _queue.value.advance();
    if (queue != null) {
      unawaited(_open(queue, autoplay: _wantPlay));
    } else if (player.playing) {
      unawaited(pause());
    }
  }

  void _onError(Object error) {
    // A load that fails says so itself.
    if (_resumeAt != null || mediaItem.value == null) return;
    if (error case PlayerException(:final index?) when index != _at) {
      if (index == _at + 1) {
        _refused = _next?.id;
        _lineUp();
      }
      return;
    }
    unawaited(_broken(error));
  }

  /// Decides between waiting for the connection and skipping the song.
  Future<void> _broken(Object error) async {
    final epoch = _epoch;
    final part = (_part?.left ?? true) ? null : _part;
    if (_handling == epoch) return;
    _handling = epoch;
    final at = _position;
    final cause = part?.failure ?? error;
    if (error is Unmixable && _mixing) {
      _unmixable.add(_queue.value.current!.item.song.key);
      return _open(_queue.value, position: at, autoplay: _wantPlay);
    }
    if (cause is Stalled || cause is TimeoutException) {
      return _hold(at);
    }
    // Another song would get the same answer.
    if (cause
        case NoConnection(:final message) || Unreachable(:final message)) {
      return _hold(at, message);
    }
    if (cause is FloodWait) return _halt(at, cause.message);
    _found();
    if (cause is SongGone) return _drop();
    final server = part?.server;
    if (server != null && part?.failure == null && !await server.alive) {
      if (epoch != _epoch) return;
      return _open(_queue.value, position: at, autoplay: _wantPlay);
    }
    if (epoch != _epoch) return;
    final title = _queue.value.current?.item.song.title ?? '';
    final why = cause is Problem ? cause.message : 'This phone can\'t play it.';
    final message = 'Skipped "$title". $why';
    final next = _queue.value.skipNext();
    if (++_failures >= _maxFailures || next == null) {
      return _halt(Duration.zero, message);
    }
    _error.value = message;
    await _open(next, autoplay: _wantPlay, keepError: true);
  }

  /// Takes a deleted song out and goes on with the next.
  Future<void> _drop() async {
    final queue = _queue.value;
    final gone = queue.current;
    if (gone == null) return;
    final message = '"${gone.item.song.title}" is no longer on Telegram.';
    final more = queue.skipNext() != null;
    final left = queue.remove(gone.id);
    if (left.current == null) return _halt(Duration.zero, message);
    if (more) {
      _error.value = message;
      return _open(left, autoplay: _wantPlay, keepError: true);
    }
    _queue.value = left;
    _show(left.current!);
    await _halt(Duration.zero, message);
  }

  static const _tapPlay = 'Connection lost. Tap play to continue.';

  /// Runs out when a lost connection is tried again.
  Timer? _retry;
  int _tries = 0;

  /// A stopwatch would stand still while the phone sleeps.
  DateTime? _lostAt;

  bool get _tooLate => switch (_lostAt) {
    final at? => DateTime.now().difference(at) >= giveUp,
    _ => false,
  };

  /// Stays on the song and tries it again until the connection is back.
  Future<void> _hold(Duration at, [String? message]) async {
    if (!_wantPlay || _tooLate) {
      return _halt(at, message ?? _tapPlay);
    }
    _epoch++;
    _pending?.complete();
    _pending = null;
    _resumeAt = at;
    _lostAt ??= DateTime.now();
    _giveUpLoad();
    _error.value = message ?? 'Connection lost. Trying again…';
    _loading.value = true;
    if (_player?.playing ?? false) _hush(true);
    _retry?.cancel();
    _retry = Timer(retry * (1 << min(_tries++, 3)), _tryAgain);
    _publish();
  }

  Future<void> _tryAgain() async {
    final at = _resumeAt;
    _retry?.cancel();
    _retry = null;
    if (at == null) return;
    if (_tooLate) return _halt(at, _tapPlay);
    await _open(_queue.value, position: at, keepError: true);
  }

  /// Telegram is connected again.
  void online() {
    if (_retry != null) unawaited(_tryAgain());
  }

  /// The connection is no longer lost, or that no longer matters.
  void _found() {
    _retry?.cancel();
    _retry = null;
    _tries = 0;
    _lostAt = null;
  }

  /// Stays on the song without the player.
  Future<void> _halt(Duration at, [String? message]) async {
    _epoch++;
    _pending?.complete();
    _pending = null;
    _found();
    _giveUpLoad();
    _resumeAt = at;
    _loading.value = false;
    _error.value = message;
    await pause();
    _publish();
  }

  // Loading progress

  void _follow(_Part? part) {
    _unfollow?.call();
    _unfollow = null;
    final loaded = part?.remote?.loaded;
    if (loaded == null) {
      _loaded.value = part == null ? 0 : 1;
      if (part != null) unawaited(_sharpen(part));
      return;
    }
    void changed() {
      _loaded.value = loaded.value;
      if (loaded.value >= 1) unawaited(_sharpen(part!));
      _prefetch();
    }

    loaded.addListener(changed);
    _unfollow = () => loaded.removeListener(changed);
    changed();
  }

  /// Whether the current song has enough for others to be loaded beside it.
  bool get _ample {
    if (_loaded.value >= 1) return true;
    if (_resumeAt != null) return false;
    if (_mixing) {
      // What has arrived can also be a large cover.
      return player.bufferedPosition - position >= const Duration(seconds: 30);
    }
    final all = mediaItem.value?.duration ?? Duration.zero;
    return all * _loaded.value - position >= const Duration(seconds: 30);
  }

  /// Loads the next song, and then the start of the one after it.
  void _prefetch() {
    final next = _next;
    if (next == null || !_ample) return;
    final remote = next.remote;
    if (!next.prefetched) {
      next.prefetched = true;
      if (remote != null) {
        remote.loaded.addListener(_prefetch);
        _fetch(remote, remote.length);
      }
    }
    if (_loaded.value < 1 || (remote?.loaded.value ?? 1) < 1) return;
    unawaited(_lookAhead());
  }

  static void _fetch(RemoteBytes remote, int bytes) => unawaited(
    remote.prefetch(bytes: bytes).then((_) {}, onError: (Object _) {}),
  );

  /// The song after the next one, and its bytes once it is open.
  int? _aheadId;
  SongBytes? _ahead;

  /// Grows with every change of it, so a late answer can be closed.
  int _aheadTurn = 0;

  QueueEntry<Playable>? get _afterNext => _queue.value.advance()?.upNext;

  Future<void> _lookAhead() async {
    final want = _afterNext;
    if (want == null || want.id == _aheadId) return;
    _dropAhead();
    if (_parts.any((p) => p.id == want.id)) return;
    _aheadId = want.id;
    final turn = _aheadTurn;
    final SongBytes bytes;
    try {
      bytes = await want.item.open();
    } catch (_) {
      // It is tried again when it is the next one.
      return;
    }
    if (turn != _aheadTurn) return bytes.cancel();
    _ahead = bytes;
    if (bytes is! RemoteBytes) return;
    bytes.priority = 8;
    // About a minute, which is also what the mixer listens to.
    final seconds = max(60, want.item.song.duration);
    _fetch(bytes, max(1 << 20, bytes.length * 60 ~/ seconds + (1 << 19)));
  }

  /// Gives the bytes of a song that was opened ahead, to go on with them.
  SongBytes? _takeAhead(int id) {
    if (_aheadId != id) return null;
    final bytes = _ahead;
    _aheadTurn++;
    _aheadId = _ahead = null;
    return bytes;
  }

  void _dropAhead() {
    final old = _ahead;
    _aheadTurn++;
    _aheadId = _ahead = null;
    if (old != null) unawaited(old.cancel());
  }

  /// Stops loading a song that no longer comes soon.
  void _tidyAhead() {
    final id = _aheadId, queue = _queue.value;
    if (id == null) return;
    if (![queue.current?.id, queue.upNext?.id, _afterNext?.id].contains(id)) {
      _dropAhead();
    }
  }

  // Lock screen

  void _show(QueueEntry<Playable> entry, {Uri? cover}) {
    final (:song, open: _, cover: find) = entry.item;
    mediaItem.add(
      MediaItem(
        id: song.key,
        title: drawable(song.title),
        artist: drawable(song.artist),
        duration: Duration(seconds: song.duration),
        artUri: cover,
      ),
    );
    final speed = speedOf?.call(song) ?? usualSpeed;
    if (speed != _speed.value) _changeSpeed(speed).ignore();
    _scrub = _sharp = null;
    mix.value = null;
    _positions.add(_position);
    if (cover == null && find != null) unawaited(_addCover(entry.id, find));
  }

  Future<void> _addCover(int id, Future<Uri?> Function() cover) async {
    final shown = mediaItem.value;
    Uri? file;
    try {
      file = await cover();
    } catch (_) {
      return;
    }
    final item = mediaItem.value;
    if (file == null || item == null || item.id != shown?.id) return;
    if (_queue.value.current?.id != id) return;
    if (_sharp == item.id) return;
    mediaItem.add(item.copyWith(artUri: file));
  }

  /// Uses the cover inside the file, as Telegram's are small.
  Future<void> _sharpen(_Part part) async {
    final find = sharpCover, bytes = part.bytes;
    final song = _queue.value.current?.item.song;
    if (find == null || part.searched || bytes is! RemoteBytes) return;
    if (song == null || _queue.value.current?.id != part.id) return;
    part.searched = true;
    Uri? file;
    try {
      final path = await bytes.completePath();
      if (path == null) {
        part.searched = false;
        return;
      }
      file = await find(song, path);
    } catch (_) {
      return;
    }
    final item = mediaItem.value;
    if (file == null || _part != part || item?.id != song.key) return;
    _sharp = song.key;
    mediaItem.add(item!.copyWith(artUri: file));
  }

  void _setDuration(Duration? duration) {
    final item = mediaItem.value;
    if (duration == null || item == null || item.duration == duration) return;
    final song = _queue.value.current?.item.song;
    final known = Duration(seconds: song?.duration ?? 0);
    if (_part?.guessed ?? false) {
      // Telegram can be wrong too.
      if (known > Duration.zero && _position <= known) return;
      if (duration < _position) return;
    }
    mediaItem.add(item.copyWith(duration: duration));
  }

  /// Makes the song longer if it goes on after its end.
  void _keepUp() {
    _setDuration(_player?.duration);
    final item = mediaItem.value, at = _position;
    final length = item?.duration ?? Duration.zero;
    if (_player?.duration == null || !(_part?.guessed ?? false)) return;
    if (at < length + const Duration(seconds: 1)) return;
    mediaItem.add(item!.copyWith(duration: at + const Duration(seconds: 30)));
  }

  void _publish() {
    if (mediaItem.value == null) return;
    final queue = _queue.value, more = queue.skipNext() != null;
    final state = _player?.processingState ?? ProcessingState.idle;
    final parked = _resumeAt != null && !_loading.value;
    final ended = !parked && state == ProcessingState.completed;
    // Between two songs the player is idle, but the controls should stay.
    final between = _loading.value || (ended && queue.advance() != null);
    final playing = between ? _wantPlay : (_player?.playing ?? false) && !ended;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          if (more) MediaControl.skipToNext,
          // Android moves the first of these to where Next was. Repeat belongs
          // there, as it brings Next back.
          if (defaultTargetPlatform == TargetPlatform.android) ...[
            if (!more) _repeatButtons[queue.repeat]!,
            queue.shuffled ? _shuffleOffButton : _shuffleButton,
            if (more) _repeatButtons[queue.repeat]!,
          ],
        ],
        androidCompactActionIndices: [0, 1, if (more) 2],
        systemActions: const {MediaAction.seek},
        processingState: switch (state) {
          _ when between => AudioProcessingState.loading,
          _ when parked || state == ProcessingState.idle =>
            _shown ? AudioProcessingState.ready : AudioProcessingState.idle,
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _position,
        bufferedPosition: _player?.bufferedPosition ?? Duration.zero,
        speed: _speed.value,
        shuffleMode: queue.shuffled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (queue.repeat) {
          Repeat.off => AudioServiceRepeatMode.none,
          Repeat.one => AudioServiceRepeatMode.one,
          Repeat.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }
}
