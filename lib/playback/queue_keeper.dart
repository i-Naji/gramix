import 'dart:async';

import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/queue_store.dart';

/// Restores the last queue and saves it while the session is open.
class QueueKeeper {
  QueueKeeper(
    this.audio,
    this.store, {
    this.every = const Duration(seconds: 15),
    this.calm = const Duration(seconds: 1),
  });
  final Playback audio;
  final QueueStore store;

  final Duration every;

  /// How long to wait after a change before saving.
  final Duration calm;

  bool _on = false;
  bool get watching => _playing != null;
  StreamSubscription<bool>? _playing;
  Timer? _ticks, _soon;
  Future<void> _saving = Future.value();

  /// [source] finds the rest of a list again.
  Future<void> begin(
    Playable Function(Song song) playable, {
    SongSource Function(SongList list)? source,
  }) async {
    _on = true;
    final saved = await store.load();
    if (!_on || watching) return;
    if (saved != null) {
      audio.restore(
        [for (final song in saved.songs) playable(song)],
        start: saved.index,
        position: saved.position,
        repeat: saved.repeat,
        cover: saved.cover,
        added: saved.added,
        from: saved.from,
        source: saved.from == null ? null : source?.call(saved.from!.list),
        byHand: saved.byHand,
        order: saved.order,
        heard: saved.heard,
        speed: saved.speed,
      );
    }
    audio.playQueue.addListener(_changed);
    audio.usual.addListener(_changed);
    _playing = audio.playbackState
        .map((state) => state.playing)
        .distinct()
        .listen((playing) {
          _ticks?.cancel();
          _ticks = playing ? Timer.periodic(every, (_) => _save()) : null;
          if (!playing) _save();
        });
  }

  /// Saves once more. Call it before playback stops and empties the queue.
  Future<void> end() async {
    _on = false;
    if (watching) {
      audio.playQueue.removeListener(_changed);
      audio.usual.removeListener(_changed);
      unawaited(_playing?.cancel());
      _playing = null;
      _ticks?.cancel();
      _soon?.cancel();
      _save();
    }
    await _saving;
  }

  void _changed() {
    _soon?.cancel();
    _soon = Timer(calm, _save);
  }

  void _save() {
    final queue = audio.playQueue.value;
    final position = audio.place;
    final cover = audio.mediaItem.value?.artUri;
    final from = audio.origin, speed = audio.usualSpeed;
    final heard = audio.heard;
    _saving = _saving
        .then(
          (_) => queue.current == null
              ? store.clear()
              : store.save(
                  queue,
                  position,
                  cover: cover,
                  from: from,
                  heard: heard,
                  speed: speed,
                ),
        )
        // A full disk should not stop the music.
        .then((_) {}, onError: (Object _) {});
  }
}
