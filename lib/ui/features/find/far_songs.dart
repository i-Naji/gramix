import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// Songs that come straight from Telegram, a page at a time.
class FarSongs extends ChangeNotifier {
  FarSongs(this._page) {
    unawaited(more());
  }

  /// A page from a position. 0 is both the start and the end.
  final Future<ChatAudioPage> Function(int from) _page;

  List<Song> songs = const [];
  bool get loaded => _loaded;
  bool _loaded = false;
  bool get ended => _end;

  Object? problem;

  static const _most = 10;
  int _next = 0;
  bool _end = false, _gone = false;
  Future<void>? _loading;

  Future<void> more() => _end || _gone ? Future.value() : _loading ??= _load();

  Future<void> _load() async {
    try {
      final had = {for (final song in songs) song.key}, before = had.length;
      // Many pages in a row can be without a song.
      for (var i = 0; i < _most && !_end && had.length == before; i++) {
        final page = await _page(_next);
        if (_gone) return;
        songs = [
          ...songs,
          for (final song in page.songs)
            if (had.add(song.key)) song,
        ];
        _end = page.next == 0 || page.next == _next;
        _next = page.next;
      }
      _loaded = true;
      problem = null;
    } catch (error) {
      problem = error;
    } finally {
      _loading = null;
    }
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
