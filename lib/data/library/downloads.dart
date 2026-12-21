import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/covers.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';

/// Off with `--dart-define=OFFLINE_SAVING=false`.
const offlineSaving = bool.fromEnvironment(
  'OFFLINE_SAVING',
  defaultValue: true,
);

/// Keeps songs on the phone, so they play without a connection.
class Downloads {
  Downloads(
    this.library,
    this.folder, {
    this.shared,
    this.changed,
    bool Function()? busy,
    this.tick = const Duration(milliseconds: 500),
    this.stall = const Duration(seconds: 60),
    this.rest = const Duration(seconds: 30),
    this.patience = const Duration(seconds: 2),
  }) : busy = busy ?? _never {
    _ready = _look();
  }

  final Library library;
  final String folder;

  /// The folder other apps can see, or null.
  final Future<String?> Function({bool ask})? shared;

  final void Function(String path)? changed;

  /// Songs that may be open. They don't move until the next start.
  final _used = <String>{};

  /// True while a song that plays needs the connection.
  final bool Function() busy;
  final Duration tick, stall;

  final Duration rest;

  final Duration patience;

  static bool _never() => false;

  /// Telegram's cache is cut down to this at every start.
  static const _cache = 1024 * 1024 * 1024;

  /// The song that is being saved, and how much of it is there.
  ValueListenable<({String file, double part})?> get now => _now;
  final _now = ValueNotifier<({String file, double part})?>(null);

  Future<void> get ready => _ready;
  late final Future<void> _ready;
  final _names = <String, SavedFile>{};

  TelegramClient? _client;
  bool _running = false, _again = false, _closed = false;
  Timer? _later;
  Future<void> _storing = Future.value();

  /// Songs that failed on this connection.
  final _tried = <String>{};

  File _at(String name) => File('$folder/$name');

  /// Compares the list with the files on the phone.
  Future<void> _look() async {
    try {
      await Directory(folder).create(recursive: true);
      final names = await library.savedFiles();
      final known = {
        for (final (:name, :cover, size: _) in names.values) ...[name, ?cover],
      };
      final here = <String>{};
      await for (final file in Directory(folder).list()) {
        final name = file.uri.pathSegments.last;
        if (known.contains(name)) {
          here.add(name);
        } else if (file is File) {
          // Left from an interrupted copy.
          await file.delete().then((_) {}, onError: (Object _) {});
        }
      }
      for (final MapEntry(:key, :value) in names.entries) {
        if (here.contains(value.name)) _names[key] = value;
      }
    } catch (_) {}
  }

  Future<File?> song(Song song) async {
    _used.add(song.uniqueId);
    return _file(song, (saved) => saved.name);
  }

  Future<File?> cover(Song song) => _file(song, (saved) => saved.cover);

  Future<File?> _file(Song song, String? Function(SavedFile) pick) async {
    if (song.uniqueId.isEmpty) return null;
    await _ready;
    final saved = _names[song.uniqueId];
    final name = saved == null ? null : pick(saved);
    if (name == null) return null;
    final file = _at(name);
    return await file.exists() ? file : null;
  }

  Future<int?> _size(String name) async {
    try {
      return await _at(name).length();
    } catch (_) {
      return null;
    }
  }

  Future<void> add(List<Song> songs) async {
    await want(songs);
    for (final song in songs) {
      await _saveLoaded(song);
    }
  }

  Future<void> want(List<Song> songs) async {
    if (_removing case final removing?) await removing;
    await library.wantToSave(songs);
    await _added([for (final song in songs) song.uniqueId]);
  }

  bool has(Song song) => _names.containsKey(song.uniqueId);

  /// Whether it is on the list, but not saved yet.
  Future<bool> waits(Song song) => library.waitsToSave(song.uniqueId);

  /// Saves a song that Telegram has already loaded.
  Future<void> _saveLoaded(Song song) async {
    final client = _client, file = song.uniqueId;
    if (client == null) return;
    try {
      final fresh = await client.refresh(song).timeout(patience);
      if (fresh == null || fresh.uniqueId != file || fresh.canSave == null) {
        return;
      }
      _permit(fresh);
      final local = await client
          .call({'@type': 'getFile', 'file_id': fresh.fileId})
          .timeout(patience);
      final path = _whole(local);
      if (path == null || _client != client) return;
      final name = await _keep(fresh, path);
      unawaited(_keepCover(client, fresh, name));
    } on _Refused catch (error) {
      if (!_closed) await library.saveFailed(file, error.message);
    } catch (_) {}
  }

  Future<void> addFiles(List<String> files) async {
    if (_removing case final removing?) await removing;
    await library.wantSaved(files);
    await _added(files);
  }

  Future<void> _added(List<String> files) async {
    _tried.removeAll(files);
    await _ready;
    _go();
  }

  Future<void> remove(Iterable<String> files) {
    final done = _remove(files);
    _removing = Future.wait([
      ?_removing,
      done.then((_) {}, onError: (Object _) {}),
    ]);
    return done;
  }

  /// A song that is saved again waits for this.
  Future<void>? _removing;

  Future<void> _remove(Iterable<String> files) async {
    await _ready;
    final names = {for (final file in files) file: ?_names.remove(file)};
    try {
      await library.unsave(files);
    } catch (_) {
      for (final MapEntry(:key, :value) in names.entries) {
        _names[key] ??= value;
      }
      rethrow;
    }
    for (final (:name, :cover, size: _) in names.values) {
      await _delete(name);
      if (cover != null) await _delete(cover);
    }
  }

  Future<void> _delete(String name) async {
    final file = _at(name);
    if (await file.exists()) await file.delete();
  }

  void start(TelegramClient client) {
    _client = client;
    unawaited(
      client
          .call({
            '@type': 'optimizeStorage',
            'size': _cache,
            'ttl': -1,
            'count': -1,
            'immunity_delay': -1,
            'file_types': [
              {'@type': 'fileTypeAudio'},
            ],
            'chat_ids': <int>[],
            'exclude_chat_ids': <int>[],
            'return_deleted_file_statistics': false,
            'chat_limit': 0,
          })
          .then((_) {}, onError: (Object _) {}),
    );
    retry();
  }

  void retry() {
    _tried.clear();
    _go();
  }

  void stop() {
    _client = null;
    _later?.cancel();
  }

  Future<void> close() async {
    _closed = true;
    stop();
    await _ready;
    await _storing;
  }

  void _go() {
    if (_running) {
      _again = true;
      return;
    }
    if (_client == null || _closed) return;
    _running = true;
    _again = false;
    unawaited(
      _work().then((_) {}, onError: (Object _) {}).whenComplete(() {
        _running = false;
        _now.value = null;
        if (_again) _go();
      }),
    );
  }

  Future<void> _work() async {
    await _ready;
    while (true) {
      final client = _client;
      if (client == null) return;
      if (busy()) {
        await Future<void>.delayed(tick);
        continue;
      }
      final song = await library.nextToSave(_tried);
      if (song == null) break;
      final file = song.uniqueId;
      try {
        await _save(client, song);
      } on _Stopped {
        continue;
      } on _Refused catch (error) {
        if (_closed) return;
        await library.saveFailed(file, error.message);
      } on FloodWait catch (error) {
        if (_client != client) continue;
        return _wait(error.wait);
      } on FileSystemException {
        return _wait(rest);
      } catch (_) {
        if (_client == client) _tried.add(file);
      }
    }
    if (_tried.isNotEmpty) _wait(rest);
  }

  void _wait(Duration time) {
    if (_client == null) return;
    _later?.cancel();
    _later = Timer(time, retry);
  }

  Future<void> _save(TelegramClient client, Song song) async {
    final file = song.uniqueId;
    _now.value = (file: file, part: 0);
    final fresh = await client.refresh(song);
    if (_client != client) throw const _Stopped();
    if (fresh == null) throw const _Refused('This post was deleted.');
    if (fresh.uniqueId != song.uniqueId) {
      await library.save([fresh]);
      throw const Problem('This post has another song now.');
    }
    if (fresh.canSave == null) {
      throw const Problem('Telegram did not say if this can be saved.');
    }
    _permit(fresh);
    final path = await _fetch(client, fresh, file);
    final name = await _keep(fresh, path);
    await _keepCover(client, fresh, name).timeout(patience, onTimeout: () {});
  }

  void _permit(Song fresh) {
    if (!fresh.canSave!) {
      throw const _Refused('This chat doesn\'t allow saving.');
    }
  }

  static String _plain(Song song) =>
      song.uniqueId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<String> _keep(Song song, String path) async {
    final to = await _store(song.uniqueId, () async {
      final ending = RegExp(r'\.[A-Za-z0-9]{1,5}$').stringMatch(path) ?? '';
      final name = '${_plain(song)}$ending';
      await _copy(path, name);
      return (name: name, cover: null, size: await _size(name));
    });
    return to.name;
  }

  /// A song without a cover is still saved.
  Future<void> _keepCover(TelegramClient client, Song song, String name) async {
    try {
      final picture = await Covers(client.call).file(song);
      if (picture == null) return;
      final cover = '${_plain(song)}.jpg';
      await _store(song.uniqueId, () async {
        if (_names[song.uniqueId]?.name != name) throw const _Stopped();
        await _copy(picture.toFilePath(), cover);
        return (name: name, cover: cover, size: _names[song.uniqueId]?.size);
      }, cover: true);
    } catch (_) {}
  }

  /// Copies a file and notes it down.
  Future<SavedFile> _store(
    String file,
    Future<SavedFile> Function() copy, {
    bool cover = false,
  }) {
    final before = _storing;
    Future<SavedFile> run() async {
      await before;
      if (_removing case final removing?) await removing;
      // A song can be saved from two sides. Only the first one counts.
      if (_closed || cover != _names.containsKey(file)) {
        throw const _Stopped();
      }
      final to = await copy(), had = _names[file];
      // Set before the write, so a removal right now sees it.
      _names[file] = to;
      var kept = false;
      try {
        kept = cover
            ? await library.savedCover(file, to)
            : await library.saved(file, name: to.name, size: to.size);
        if (!kept) throw const _Stopped();
        return to;
      } finally {
        if (!kept) {
          if (_names[file] == to) {
            had == null ? _names.remove(file) : _names[file] = had;
          }
          await _delete(cover ? to.cover! : to.name);
        }
      }
    }

    final done = run();
    _storing = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// Copies to a temporary name first.
  Future<void> _copy(String path, String name) async {
    final part = await File(path).copy('$folder/$name.part');
    await part.rename('$folder/$name');
  }

  void _cancel(TelegramClient client, int id) {
    if (TelegramBytes.uses(id)) return;
    client
        .call({
          '@type': 'cancelDownloadFile',
          'file_id': id,
          'only_if_pending': false,
        })
        .then((_) {}, onError: (Object _) {})
        .ignore();
  }

  static String? _whole(Json file) => switch (file['local']) {
    {'is_downloading_completed': true, 'path': final String path}
        when path.isNotEmpty =>
      path,
    _ => null,
  };

  Future<String> _fetch(TelegramClient client, Song song, String name) async {
    final quiet = Stopwatch()..start();
    final id = song.fileId;
    var had = -1;
    while (true) {
      if (_client != client || !await library.wantsSaved(name)) {
        _cancel(client, id);
        throw const _Stopped();
      }
      final file = await client.call({'@type': 'getFile', 'file_id': id});
      if (_whole(file) case final path?) return path;
      final local = file['local'] as Json? ?? const {};
      final size = local['downloaded_size'] as int? ?? 0;
      if (size > had) {
        had = size;
        quiet.reset();
      }
      if (quiet.elapsed > stall) {
        _cancel(client, id);
        throw const Stalled();
      }
      _now.value = (file: name, part: (size / song.size).clamp(0, 1));
      // While it plays, the player decides which part comes first.
      if (local['is_downloading_active'] != true && !TelegramBytes.uses(id)) {
        await client.call({
          '@type': 'downloadFile',
          'file_id': id,
          'priority': 1,
          'offset': 0,
          'limit': 0,
          'synchronous': false,
        });
      }
      await Future<void>.delayed(tick);
    }
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

/// An error that another try would not fix.
class _Refused extends Problem {
  const _Refused(super.message);
}
