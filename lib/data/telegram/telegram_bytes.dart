import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/remote_bytes.dart';

/// The connection stopped delivering.
class Stalled extends Problem {
  const Stalled()
    : super('The connection stalled. Check the proxy and try again.');
}

/// Streams one song from Telegram.
class TelegramBytes implements RemoteBytes {
  TelegramBytes(
    this.call,
    this.song,
    this.updates, {
    this._priority = 32,
    this.stall = const Duration(seconds: 30),
    this.patience = const Duration(seconds: 1),
    this.lost = const Duration(milliseconds: 1500),
    this.online = _always,
  });
  static bool _always() => true;

  final Invoke call;
  final Song song;

  final Stream<Json> updates;

  final Duration stall;

  /// How long a reader waits before it moves the download again.
  final Duration patience;

  /// How long one part may be missing while later ones arrive.
  final Duration lost;

  /// Whether Telegram is connected.
  final bool Function() online;

  static const _enough = 16 * 1024;
  static const _near = 512 * 1024;
  static const _tick = Duration(milliseconds: 250);
  static const _maxDeaths = 5;

  /// The last reader of each file. Closing one copy keeps the other going.
  static final _owners = <int, TelegramBytes>{};

  /// Whether a player needs this file right now.
  static bool uses(int fileId) {
    final owner = _owners[fileId];
    return owner != null &&
        (owner._waiting > 0 || (owner._limit == 0 && owner._mine));
  }

  @override
  int get length => song.size;
  @override
  String get mime => song.mime;

  @override
  bool get complete => _complete;
  @override
  ValueListenable<double> get loaded => _loaded;
  final _loaded = ValueNotifier(0.0);

  StreamSubscription<Json>? _subscription;
  Completer<void> _change = Completer();
  bool _cancelled = false;
  int _priority;

  /// Where the first missing byte is, how long that has not moved, and how
  /// much was here when it did.
  int _front = -1, _before = 0;
  final _stuck = Stopwatch()..start();
  Timer? _watch;

  /// How often the missing part was asked for again.
  int _again = 0;

  int? _window;
  int _limit = 0;
  final _sinceAsk = Stopwatch()..start();

  String _path = '';
  int _offset = 0, _prefix = 0, _size = 0;
  bool _active = false, _complete = false;

  /// False when the download was started to save the song.
  bool _mine = false;

  /// Time without a new byte, shared by all readers of the song.
  final _silence = Stopwatch()..start();
  int _waiting = 0;

  /// Downloads in a row that ended without a new byte.
  int _deaths = 0;

  @override
  bool get stalled => _stalled;
  bool _stalled = false;

  @override
  set priority(int value) {
    if (value == _priority) return;
    _priority = value;
    final at = _window;
    if (at == null || !_active || _cancelled) return;
    unawaited(_ask(at, _limit).then((_) {}, onError: (Object _) {}));
  }

  @override
  Future<String?> completePath() async {
    await _refresh();
    if (!_complete || _path.isEmpty) return null;
    final file = File(_path);
    return await file.exists() && await file.length() == length ? _path : null;
  }

  @override
  Future<void> prefetch({int bytes = 1024 * 1024}) async {
    _listen();
    final want = min(bytes, length), at = _window;
    if (at == null) return _ask(0, want);
    // Without a limit it is read already, which loads all of it. What is
    // before a later window is here.
    if (_limit > 0 && at + _limit < want) await _ask(at, want - at);
  }

  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    if (_waiting++ == 0) _silence.reset();
    try {
      return await _wait(start, end, current, newest ?? () => true);
    } on TimeoutException {
      _stalled = true;
      throw const Stalled();
    } finally {
      _waiting--;
    }
  }

  Future<Uint8List> _wait(
    int start,
    int end,
    bool Function() current,
    bool Function() newest,
  ) async {
    void guard() {
      if (_cancelled || !current()) throw const Problem('Seek superseded');
    }

    guard();
    _listen();
    if (_window == null || _limit != 0) await _ask(start, 0);
    final need = min(_enough, end - start);
    var first = true;
    while (true) {
      guard();
      // Taken before the check, so an update in between still wakes us.
      final change = _change.future;
      final ready = await _ready(start);
      guard();
      if (ready >= need) return _load(start, min(end, start + ready));
      if (_silence.elapsed >= stall) {
        _stalled = true;
        throw const Stalled();
      }
      if (newest()) {
        await _steer(start, first: first);
        first = false;
      }
      try {
        await change.timeout(_tick);
      } on TimeoutException {
        guard();
        await _refresh();
      }
    }
  }

  /// Moves or restarts the download when it is not heading for [start].
  Future<void> _steer(int start, {required bool first}) async {
    final at = _window;
    final rested = _sinceAsk.elapsed >= patience;
    if (at == null) return _ask(start, 0);
    final reached = _offset == at ? at + _prefix : at;
    if (start < at || start > reached + _near) {
      // A new reader is usually a seek, so it goes first.
      if (first || rested) await _ask(start, 0);
    } else if (!_active && rested) {
      if (!online()) {
        // Downloads can end at once then, which says nothing about the song.
        _deaths = 0;
        return;
      }
      if (++_deaths > _maxDeaths) {
        throw const Problem('Telegram could not send this song.');
      }
      await _ask(start, 0);
    }
  }

  Future<void> _ask(int offset, int limit) async {
    _owners[song.fileId] = this;
    _mine = true;
    if (!_active || offset != _window) {
      _before = _size;
      _stuck.reset();
    }
    _window = offset;
    _limit = limit;
    _sinceAsk.reset();
    _watch ??= Timer.periodic(lost ~/ 6, (_) => unawaited(_unblock()));
    try {
      _absorb(
        await call({
          '@type': 'downloadFile',
          'file_id': song.fileId,
          'priority': _priority,
          'offset': offset,
          'limit': limit,
          'synchronous': false,
        }),
      );
    } catch (_) {
      _window = null;
      _mine = false;
      rethrow;
    }
  }

  /// TDLib loads many parts at once. If the connection of one of them hangs,
  /// it can wait for that part for half a minute, while all later ones are
  /// here. A new download asks for it again and keeps the others.
  Future<void> _unblock() async {
    final at = _front, window = _window, limit = _limit;
    if (_complete || _cancelled) return _watch?.cancel();
    if (!_active || !_mine || window == null || at < window) return;
    if (_owners[song.fileId] != this) return;
    final left = _limit == 0 ? 0 : window + _limit - at;
    if (at >= length || left < 0 || (_limit > 0 && left == 0)) return;
    // The next try can meet the same bad connection, so the second one is as
    // quick as the first.
    final wait =
        lost * (_waiting > 0 ? 1 : 3) * (1 << (_again - 1).clamp(0, 3));
    // On a slow line parts only arrive out of order, and what was asked for
    // comes even if it is cancelled. So a lot has to be here after the missing
    // part, or all the rest.
    final passed = _size - _before;
    if (passed <= 0 || _stuck.elapsed < wait) return;
    if (passed < 1024 * 1024 && _silence.elapsed < lost * 2) return;
    _again++;
    _stuck.reset();
    _sinceAsk.reset();
    try {
      await call({
        '@type': 'cancelDownloadFile',
        'file_id': song.fileId,
        'only_if_pending': false,
      });
      // A reader may have moved it meanwhile, or another one of this song.
      if (_cancelled || _window != window || _limit != limit) return;
      if (_owners[song.fileId] == this) await _ask(at, left);
    } catch (_) {
      // Whoever waits for it asks again.
    }
  }

  @override
  Future<int> here(int start) async =>
      _cancelled ? 0 : max(0, await _ready(start));

  /// How many bytes are on disk from [start] on, without a gap.
  Future<int> _ready(int start) async {
    if (_complete) return length - start;
    final end = _offset + _prefix;
    if (start >= _offset && start <= end) return end - start;
    final reply = await call({
      '@type': 'getFileDownloadedPrefixSize',
      'file_id': song.fileId,
      'offset': start,
    });
    return reply['size'] as int;
  }

  Future<Uint8List> _load(int start, int end) async {
    // TDLib renames the file when the download ends, so try twice.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0 || _path.isEmpty) await _refresh();
      try {
        final file = await File(_path).open();
        try {
          await file.setPosition(start);
          final data = await file.read(end - start);
          if (data.isNotEmpty) return data;
        } finally {
          await file.close();
        }
      } on FileSystemException {
        continue;
      }
    }
    throw const Problem('This song is missing from the cache. Try again.');
  }

  void _listen() => _subscription ??= updates.listen(_absorb);

  Future<void> _refresh() async =>
      _absorb(await call({'@type': 'getFile', 'file_id': song.fileId}));

  void _absorb(Json file) {
    final local = file['local'] as Json?;
    if (local == null || _cancelled) return;
    _path = local['path'] as String? ?? '';
    _active = local['is_downloading_active'] == true;
    if (!_active) _mine = false;
    _complete = local['is_downloading_completed'] == true;
    _offset = local['download_offset'] as int? ?? 0;
    _prefix = local['downloaded_prefix_size'] as int? ?? 0;
    final size = local['downloaded_size'] as int? ?? 0;
    if (_offset + _prefix != _front) {
      _front = _offset + _prefix;
      _before = size;
      _again = 0;
      _stuck.reset();
    }
    if (size > _size) {
      _silence.reset();
      _stalled = false;
      _deaths = 0;
    }
    _size = size;
    _loaded.value = _complete ? 1 : min(1, (_offset + _prefix) / length);
    _wake();
  }

  void _wake() {
    final old = _change;
    _change = Completer();
    old.complete();
  }

  @override
  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    _watch?.cancel();
    _wake();
    await _subscription?.cancel();
    if (_owners[song.fileId] != this) return;
    _owners.remove(song.fileId);
    try {
      await call({
        '@type': 'cancelDownloadFile',
        'file_id': song.fileId,
        'only_if_pending': false,
      }).timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}
