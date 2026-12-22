import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_file.dart';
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
    _moving = _ready.then((_) => _move());
  }

  final Library library;
  final String folder;

  /// The folder other apps can see, or null.
  final Future<String?> Function({bool ask})? shared;

  final void Function(String path)? changed;

  String? get place => _place;
  String? _place;

  /// Whether songs stay after signing out.
  bool get keepsFiles =>
      _place != null ||
      _names.values.any((saved) => saved.name.startsWith(_outside));

  /// Prefix for songs in the shared folder.
  static const _outside = 'shared/';

  /// Prefix for a copy that isn't done yet.
  static const _half = '.gramix-copy-';
  static final _halves = RegExp(r'^\.gramix-copy-\d+\.\w+$');

  /// Files that were there before their song was saved.
  final _reused = <String>{};

  /// Songs that may be open. They don't move until the next start.
  final _used = <String>{};
  Future<void> _moving = Future.value();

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

  ValueListenable<String?> get problem => _problem;
  final _problem = ValueNotifier<String?>(null);

  Future<void> get ready => _ready;
  late final Future<void> _ready;
  final _names = <String, SavedFile>{};

  TelegramClient? _client;
  bool _running = false, _again = false, _closed = false;
  Timer? _later;
  Future<void> _storing = Future.value();

  /// Songs that failed on this connection.
  final _tried = <String>{};

  String? _path(String name) => !name.startsWith(_outside)
      ? '$folder/$name'
      : _place == null
      ? null
      : '$_place/${name.substring(_outside.length)}';

  /// Left out of backups, so a restore can be told from deleted files.
  File get _mark => File('$folder/here');

  Future<void> _find({bool ask = false}) async {
    try {
      _place = await shared?.call(ask: ask);
    } catch (_) {
      _place = null;
    }
  }

  /// Compares the list with the files on the phone.
  Future<void> _look() async {
    try {
      await Directory(folder).create(recursive: true);
      await _find();
      final names = await library.savedFiles();
      final known = {
        for (final (:name, :cover, size: _) in names.values) ...[name, ?cover],
      };
      final mark = _mark;
      final restored = !await mark.exists();
      final here = <String>{};
      await for (final file in Directory(folder).list()) {
        final name = file.uri.pathSegments.last;
        if (known.contains(name)) {
          here.add(name);
        } else if (file is File && file.path != mark.path) {
          // Left from an interrupted copy.
          await file.delete().then((_) {}, onError: (Object _) {});
        }
      }
      final outside = await _seen();
      for (final MapEntry(:key, :value) in names.entries) {
        final name = value.name;
        if (!name.startsWith(_outside)) {
          here.contains(name)
              ? _names[key] = value
              : await library.saveAgain(key);
        } else if (outside == null || outside.contains(name)) {
          _names[key] = value;
        } else if (restored) {
          await library.saveAgain(key);
        } else {
          // Deleted by the user, so it isn't downloaded again.
          _names[key] = value;
          await remove([key], looking: true);
        }
      }
      if (_place != null) await mark.create();
    } catch (_) {}
  }

  /// The names in the shared folder, or null when it can't be read.
  Future<Set<String>?> _seen() async {
    final place = _place;
    if (place == null) return null;
    try {
      final names = <String>{};
      await for (final file in (await Directory(
        place,
      ).create(recursive: true)).list()) {
        final name = file.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
        if (_halves.hasMatch(name)) {
          await file.delete().then((_) {}, onError: (Object _) {});
        } else {
          names.add('$_outside$name');
        }
      }
      return names;
    } on FileSystemException {
      return null;
    }
  }

  /// Moves songs from our own folder to the shared one.
  Future<void> _move() async {
    try {
      for (final MapEntry(key: file, value: saved) in [..._names.entries]) {
        if (_closed || _place == null) return;
        if (saved.name.startsWith(_outside) || _used.contains(file)) continue;
        final song = await library.songOf(file);
        final old = File('$folder/${saved.name}');
        if (song == null || !await old.exists()) continue;
        if (_removing case final removing?) await removing;
        final name = await _copyOut(old.path, song);
        if (name == null) continue;
        final reused = _reused.remove(name), size = await _size(name);
        final kept =
            _names.containsKey(file) &&
            await library.saved(
              file,
              name: name,
              cover: saved.cover,
              size: size,
            );
        if (!kept || !_names.containsKey(file)) {
          if (!reused) await _delete(name, size);
          continue;
        }
        _names[file] = (
          name: name,
          cover: _names[file]?.cover ?? saved.cover,
          size: size,
        );
        if (!_used.contains(file)) await old.delete();
      }
    } catch (_) {
      // No room for a second copy. The next start tries again.
    }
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
    final path = name == null ? null : _path(name);
    if (path == null) return null;
    final file = File(path);
    if (await file.exists() &&
        (name != saved!.name || await _isOurs(name!, saved.size))) {
      return file;
    }
    // Deleted or replaced by the user.
    if (name!.startsWith(_outside)) await remove([song.uniqueId]);
    return null;
  }

  Future<int?> _size(String name) async {
    try {
      return await File(_path(name)!).length();
    } catch (_) {
      return null;
    }
  }

  /// False if the file there is not the one we saved.
  Future<bool> _isOurs(String name, int? size) async =>
      size == null || !name.startsWith(_outside) || await _size(name) == size;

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
      await _moving;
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
    if (_place == null && shared != null) {
      await _find(ask: true);
      if (_place != null) {
        await _mark.create();
        _moving = _moving.then((_) => _move());
      }
    }
    _go();
  }

  Future<void> remove(Iterable<String> files, {bool looking = false}) {
    final done = _remove(files, looking: looking);
    _removing = Future.wait([
      ?_removing,
      done.then((_) {}, onError: (Object _) {}),
    ]);
    return done;
  }

  /// A song that is saved again waits for this.
  Future<void>? _removing;

  Future<void> _remove(Iterable<String> files, {required bool looking}) async {
    if (!looking) await _ready;
    bool out(String file) => _names[file]?.name.startsWith(_outside) ?? false;
    if (_place == null && files.any(out)) {
      await _find(ask: true);
      if (_place == null) files = files.where((file) => !out(file)).toList();
    }
    final names = {for (final file in files) file: ?_names.remove(file)};
    final gone = [
      for (final (:name, :cover, :size) in names.values) ...[
        if (!_reused.contains(name)) (name, size),
        if (cover != null) (cover, null),
      ],
    ];
    try {
      await library.unsave(files);
    } catch (_) {
      for (final MapEntry(:key, :value) in names.entries) {
        _names[key] ??= value;
      }
      rethrow;
    }
    for (final (name, size) in gone) {
      await _delete(name, size);
    }
  }

  /// Leaves a file of another [size] alone.
  Future<void> _delete(String name, int? size) async {
    final path = _path(name);
    if (path == null ||
        !await File(path).exists() ||
        !await _isOurs(name, size)) {
      return;
    }
    await File(path).delete();
    if (name.startsWith(_outside)) changed?.call(path);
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
    await _moving;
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
    await _moving;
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
        _problem.value = null;
      } on _Stopped {
        continue;
      } on _Refused catch (error) {
        if (_closed) return;
        await library.saveFailed(file, error.message);
      } on FloodWait catch (error) {
        if (_client != client) continue;
        return _wait(error.wait);
      } on FileSystemException catch (error) {
        // 28 is a full disk on both systems.
        _problem.value = error.osError?.errorCode == 28
            ? 'There is no space left on this phone.'
            : 'The songs could not be saved on this phone.';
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
      var name = await _copyOut(path, song);
      if (name == null) {
        final ending = RegExp(r'\.[A-Za-z0-9]{1,5}$').stringMatch(path) ?? '';
        name = '${_plain(song)}$ending';
        await _copy(path, name);
      }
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
          if (cover || !_reused.contains(to.name)) {
            cover
                ? await _delete(to.cover!, null)
                : await _delete(to.name, to.size);
          }
        }
        if (!cover) _reused.remove(to.name);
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

  /// Copies a song to the shared folder. Null when it can't go there.
  Future<String?> _copyOut(String path, Song song) async {
    final place = _place, ending = songEnding(path, song.mime);
    if (place == null || ending == null) return null;
    final half = File('$place/$_half${song.uniqueId.hashCode}$ending');
    try {
      await Directory(place).create(recursive: true);
      final whole = songFile(song, ending), size = await File(path).length();
      final base = whole.substring(0, whole.length - ending.length);
      final ours = {for (final saved in _names.values) saved.name};
      var copied = false;
      for (var i = 1; i < 100; i++) {
        final name = i == 1 ? whole : '$base ($i)$ending';
        final file = File('$place/$name');
        if (await file.exists()) {
          // It can be from before a sign out.
          if (await file.length() == size &&
              !ours.contains('$_outside$name') &&
              await _alike(file, File(path))) {
            _reused.add('$_outside$name');
            return '$_outside$name';
          }
          continue;
        }
        if (!copied) await File(path).copy(half.path);
        copied = true;
        try {
          await half.rename(file.path);
        } on FileSystemException {
          // The name can belong to a file of another app that we can't see.
          if (i < 10) continue;
          rethrow;
        }
        changed?.call(file.path);
        return '$_outside$name';
      }
    } on FileSystemException catch (error) {
      await half.delete().then((_) {}, onError: (Object _) {});
      if (error.osError?.errorCode == 28) rethrow;
    }
    return null;
  }

  /// Whether two files are the same. False when one can't be read.
  static Future<bool> _alike(File a, File b) async {
    RandomAccessFile? one, two;
    try {
      one = await a.open();
      two = await b.open();
      while (true) {
        final left = await one.read(1 << 18), right = await two.read(1 << 18);
        if (!listEquals(left, right)) return false;
        if (left.isEmpty) return true;
      }
    } on FileSystemException {
      return false;
    } finally {
      await one?.close();
      await two?.close();
    }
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
