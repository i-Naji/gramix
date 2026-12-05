import 'dart:async';

import 'package:gramix/data/telegram/song.dart';

/// Counts a play after 30 seconds of sound, or half of a short song.
class Listening {
  Listening(this.onHeard, {this.clock = DateTime.now});
  final void Function(Song) onHeard;
  final DateTime Function() clock;

  Song? _song;
  Duration _heard = Duration.zero;
  DateTime? _since;
  Timer? _timer;
  bool _counted = false;

  void update(
    Song? song, {
    required bool playing,
    Duration at = const Duration(seconds: 1),
  }) {
    // Back at the start after it counted, so it plays once more.
    final again = _counted && at < const Duration(seconds: 1);
    if (song?.key != _song?.key || again) {
      _pause();
      _song = song;
      _heard = Duration.zero;
      _counted = false;
    }
    if (!playing || song == null || _counted) return _pause();
    if (_since != null) return;
    _since = clock();
    _timer = Timer(_needed(song) - _heard, () {
      _counted = true;
      _pause();
      onHeard(song);
    });
  }

  void stop() => _pause();

  void _pause() {
    _timer?.cancel();
    _timer = null;
    if (_since case final since?) _heard += clock().difference(since);
    _since = null;
  }

  Duration _needed(Song song) => song.duration > 0 && song.duration < 60
      ? Duration(milliseconds: song.duration * 500)
      : const Duration(seconds: 30);
}
