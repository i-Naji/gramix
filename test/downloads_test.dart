import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart' hide Downloads;
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

/// Telegram with files that arrive in a few steps.
class _Files extends FakeClient {
  _Files(this.folder);
  final Directory folder;
  bool? allowed = true;
  bool online = true;
  Object? broken;

  Completer<void>? cover;
  final gone = <int>{};

  final swapped = <int, String>{};
  final loads = <int>[];
  final _got = <int, int>{};
  final _active = <int>{};

  /// Posts that need a connection.
  final far = <int>{};

  /// Marks a song as fully loaded.
  void played(int id) => _got[id] = 30;

  @override
  Future<Song?> refresh(Song song) async => far.contains(song.messageId)
      ? await Completer<Song?>().future
      : gone.contains(song.messageId)
      ? null
      : Song(
          chatId: song.chatId,
          messageId: song.messageId,
          date: song.date,
          fileId: song.messageId,
          size: 30,
          duration: 1,
          title: song.title,
          artist: song.artist,
          mime: song.mime,
          uniqueId: swapped[song.messageId] ?? song.uniqueId,
          canSave: allowed,
          coverFileId: cover == null ? null : 900,
        );

  @override
  Future<Json> call(Json request) async {
    log.add(request['@type'] as String);
    if (broken != null) throw broken!;
    final id = request['file_id'] as int? ?? 0;
    if (id == 900) {
      log.add('downloadFile cover');
      await cover?.future;
      final path = '${folder.path}/cover.jpg';
      File(path).writeAsStringSync('picture');
      return {
        'local': {'path': path, 'is_downloading_completed': true},
      };
    }
    switch (request['@type']) {
      case 'downloadFile':
        loads.add(id);
        _active.add(id);
      case 'cancelDownloadFile':
        _active.remove(id);
      case 'getFile':
        if (online && _active.contains(id)) {
          _got[id] = (_got[id] ?? 0) + 10;
        }
        final done = (_got[id] ?? 0) >= 30;
        final path = '${folder.path}/$id.mp3';
        if (done) File(path).writeAsStringSync('song $id');
        return {
          'local': {
            'path': done ? path : '',
            'downloaded_size': _got[id] ?? 0,
            'is_downloading_active': _active.contains(id) && !done,
            'is_downloading_completed': done,
          },
        };
    }
    return {'@type': 'ok'};
  }
}

/// A library that answers late.
class _Notes extends Library {
  _Notes(super.db);
  Completer<void>? noting;
  bool full = false, stuck = false;
  int notes = 0, asked = 0;
  @override
  Future<Song?> nextToSave(Set<String> except) {
    asked++;
    return super.nextToSave(except);
  }

  @override
  Future<void> unsave(Iterable<String> files) async {
    if (stuck) throw Exception('stuck');
    return super.unsave(files);
  }

  @override
  Future<bool> saved(
    String file, {
    required String name,
    String? cover,
    int? size,
  }) async {
    if (full) throw Exception('full');
    final kept = await super.saved(file, name: name, cover: cover, size: size);
    notes++;
    await noting?.future;
    return kept;
  }
}

void main() {
  late Directory folder;
  late _Notes library;
  late Downloads downloads;
  late _Files client;

  Downloads open() => Downloads(
    library,
    '${folder.path}/songs',
    tick: const Duration(milliseconds: 2),
    stall: const Duration(milliseconds: 60),
    rest: const Duration(milliseconds: 40),
    patience: const Duration(milliseconds: 20),
  );

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gramix-downloads-');
    library = _Notes(LibraryDb(NativeDatabase.memory()));
    await library.save([for (var i = 1; i < 5; i++) song(i)]);
    client = _Files(folder);
    downloads = open();
  });
  tearDown(() async {
    await downloads.close();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await library.close();
    await folder.delete(recursive: true);
  });

  Future<Map<String, SaveState>> states() => library.saves().first;
  Future<void> until(Future<bool> Function() done) async {
    for (var i = 0; i < 300; i++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('It never happened: ${await states()}');
  }

  Future<bool> saved(int i) async =>
      (await states())['u1-$i'] == SaveState.done;

  test('saves songs one after another', () async {
    downloads.start(client);
    await downloads.add([song(1), song(2)]);
    await until(() async => await saved(1) && await saved(2));
    expect(client.loads.toSet(), {1, 2});
    final file = await downloads.song(song(1));
    expect(await file!.readAsString(), 'song 1');
    expect(await downloads.song(song(3)), isNull);
    expect(await library.savedSize().first, 2);
    await until(() async => downloads.now.value == null);
  });

  group('without a connection', () {
    Future<Set<String>> done() async => {
      for (final MapEntry(:key, :value)
          in (await library.saves().first).entries)
        if (value == SaveState.done) key,
    };
    Future<void> rest() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    test('a song that was played is saved, whatever waits before it', () async {
      client
        ..online = false
        ..far.add(1)
        ..played(2);
      downloads.start(client);
      await downloads.add([song(1)]);
      await downloads.add([song(2)]);
      expect(await done(), {'u1-2'});
      expect(downloads.has(song(2)), isTrue);
      expect(downloads.has(song(1)), isFalse);
      expect((await downloads.song(song(2)))!.readAsStringSync(), 'song 2');
    });

    test('a cover that does not come holds up nothing', () async {
      client
        ..online = false
        ..cover = Completer()
        ..played(1)
        ..played(2);
      downloads.start(client);
      await downloads.add([song(1)]);
      await downloads.add([song(2)]);
      expect(await done(), {'u1-1', 'u1-2'});
      client.cover!.complete();
      await until(() async => await downloads.cover(song(1)) != null);
      await until(() async => await downloads.cover(song(2)) != null);
    });

    test('a song that is cancelled as it is noted down stays away', () async {
      client
        ..online = false
        ..played(1);
      final noted = library.noting = Completer();
      downloads.start(client);
      final adding = downloads.add([song(1)]);
      await until(() async => library.notes > 0);
      await downloads.remove(['u1-1']);
      noted.complete();
      await adding;
      await rest();
      expect(downloads.has(song(1)), isFalse);
      expect(await downloads.waits(song(1)), isFalse);
      expect(await downloads.song(song(1)), isNull);
      library.noting = null;
      await downloads.add([song(1)]);
      expect(await done(), {'u1-1'});
    });

    test('a song that could not be noted down is tried again', () async {
      client.played(1);
      library.full = true;
      downloads.start(client);
      await downloads.add([song(1)]);
      await rest();
      expect(downloads.has(song(1)), isFalse);
      library.full = false;
      downloads.retry();
      await until(() => saved(1));
      expect(await downloads.song(song(1)), isNotNull);
    });

    test('only a song that needs the connection waits for it', () async {
      client
        ..online = false
        ..far.add(1)
        ..played(2);
      downloads.start(client);
      await downloads.add([song(1), song(2)]);
      expect(await downloads.waits(song(1)), isTrue);
      expect(await downloads.waits(song(2)), isFalse);
      client.allowed = false;
      client.played(3);
      await downloads.add([song(3)]);
      expect(await downloads.waits(song(3)), isFalse);
    });

    test('a chat that forbids saving still does', () async {
      client
        ..online = false
        ..allowed = false
        ..played(1);
      downloads.start(client);
      await downloads.add([song(1)]);
      await rest();
      expect(await done(), isEmpty);
      expect(await library.saveProblem('u1-1'), contains('allow'));
    });
  });

  test('songs wait for a connection, also through a restart', () async {
    await downloads.add([song(1)]);
    expect(await states(), {'u1-1': SaveState.waiting});
    await downloads.close();
    downloads = open()..start(client);
    await until(() => saved(1));
  });

  test('a chat that forbids saving is respected', () async {
    client.allowed = false;
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() async => (await states())['u1-1'] == SaveState.failed);
    expect(await library.saveProblem('u1-1'), contains('allow'));
    expect(client.loads, isEmpty);
    expect(await downloads.song(song(1)), isNull);
  });

  test('when we cannot tell, it asks again before it saves', () async {
    client.allowed = null;
    downloads.start(client);
    await downloads.add([song(1)]);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(await states(), {'u1-1': SaveState.waiting});
    expect(client.loads, isEmpty);
    client.allowed = true;
    await until(() => saved(1));
  });

  test('a post with another song now is not saved as the old one', () async {
    client.swapped[1] = 'other';
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() async => (await states()).isEmpty);
    expect(client.loads, isEmpty);
    expect(Directory('${folder.path}/songs').listSync(), isEmpty);
  });

  test('a stalled song does not go on behind our back', () async {
    client.online = false;
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() async => client.log.contains('cancelDownloadFile'));
    expect(await states(), {'u1-1': SaveState.waiting});
  });

  test('a file nobody knows is cleaned up', () async {
    await downloads.close();
    final lost = File('${folder.path}/songs/u1-1.mp3')..writeAsStringSync('x');
    downloads = open();
    await downloads.ready;
    expect(lost.existsSync(), isFalse);
  });

  test('a saved song stays when its post gets another one', () async {
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await library.save([song(1, unique: 'new')]);
    Future<List<String>> here() async => [
      for (final s in await library.page(within: const Within(saved: true)))
        s.uniqueId,
    ];
    expect(await here(), ['u1-1']);
    expect((await library.page()).map((s) => s.uniqueId), contains('new'));
    await downloads.remove(['u1-1']);
    expect(
      (await library.page()).map((s) => s.uniqueId),
      isNot(contains('u1-1')),
    );
  });

  Future<Set<String>> kept() async => {
    for (final s in await library.page(within: const Within(saved: true)))
      s.uniqueId,
  };

  test('a post that changes twice loses neither saved song', () async {
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await library.save([song(1, unique: 'new')]);
    client.swapped[1] = 'new';
    await downloads.addFiles(['new']);
    await until(() async => (await states())['new'] == SaveState.done);
    await library.remove(1, [1]);
    expect(await kept(), {'u1-1', 'new'});
    final gone = (await library.page()).where((s) => s.messageId < 0);
    await library.remove(1, [for (final s in gone) s.messageId]);
    expect(await kept(), {'u1-1', 'new'});
  });

  test('both copies of a saved song can change at once', () async {
    await library.save([song(2, unique: 'u1-1')]);
    downloads.start(client);
    client.swapped[2] = 'u1-1';
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await library.save([song(1, unique: 'x'), song(2, unique: 'y')]);
    expect(await kept(), {'u1-1'});
  });

  test('a late cover does not bring a removed song back', () async {
    client.cover = Completer();
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await until(() async => client.log.contains('downloadFile cover'));
    await downloads.remove(['u1-1']);
    client.online = false;
    client._got.clear();
    await downloads.add([song(1)]);
    client.cover!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect((await states())['u1-1'], isNot(SaveState.done));
  });

  test('a song that left before the yes is not waited for', () async {
    final (:files, size: _) = await library.notSaved();
    await library.remove(1, [1]);
    await downloads.addFiles(files);
    expect((await states()).keys, isNot(contains('u1-1')));
    expect(await states(), hasLength(3));
  });

  test('a song that failed is taken along by the next try', () async {
    await downloads.add([song(1)]);
    await library.saveFailed('u1-1', 'No room.');
    final (:files, size: _) = await library.notSaved();
    expect(files, contains('u1-1'));
    await downloads.addFiles(files);
    expect((await states())['u1-1'], SaveState.waiting);
  });

  test('a song that is gone before it was saved is not waited for', () async {
    await downloads.add([song(1), song(2)]);
    await library.remove(1, [1]);
    expect(await states(), {'u1-2': SaveState.waiting});
  });

  test('a stalled song goes on when the connection is back', () async {
    client.online = false;
    downloads.start(client);
    await downloads.add([song(1)]);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(await states(), {'u1-1': SaveState.waiting});
    client.online = true;
    await until(() => saved(1));
  });

  test('taking a song off the list stops it and leaves no file', () async {
    client.online = false;
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() async => client.loads.isNotEmpty);
    await downloads.remove(['u1-1']);
    await until(() async => client.log.contains('cancelDownloadFile'));
    client.online = true;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(Directory('${folder.path}/songs').listSync(), isEmpty);
  });

  test('removing a saved song deletes its file', () async {
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await downloads.remove(['u1-1']);
    expect(await downloads.song(song(1)), isNull);
    expect(Directory('${folder.path}/songs').listSync(), isEmpty);
    expect(await states(), isEmpty);
  });

  test(
    'a download that could not be taken off the list is still there',
    () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      library.stuck = true;
      await expectLater(downloads.remove(['u1-1']), throwsException);
      library.stuck = false;
      expect(downloads.has(song(1)), isTrue);
      expect(await downloads.song(song(1)), isNotNull);
    },
  );

  test('while something plays, nobody asks what comes next', () async {
    await downloads.close();
    var plays = true;
    downloads = Downloads(
      library,
      '${folder.path}/songs',
      busy: () => plays,
      tick: const Duration(milliseconds: 2),
    )..start(client);
    await downloads.add([song(1)]);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(library.asked, lessThan(3));
    plays = false;
    await until(() => saved(1));
  });

  test('a file that is missing after a restore is loaded again', () async {
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await downloads.close();
    Directory('${folder.path}/songs').deleteSync(recursive: true);
    downloads = open();
    expect(await downloads.song(song(1)), isNull);
    expect(await states(), {'u1-1': SaveState.waiting});
    downloads.start(client);
    await until(() => saved(1));
  });

  test('half a copy is never taken for a song', () async {
    await downloads.close();
    final part = File('${folder.path}/songs/u1-1.mp3.part')
      ..writeAsStringSync('so');
    downloads = open();
    await downloads.song(song(1));
    expect(part.existsSync(), isFalse);
  });

  test('a saved song stays when its last post is deleted', () async {
    await library.save([song(9, chat: 2, unique: 'u1-1')]);
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() => saved(1));
    await library.remove(1, [1, 2]);
    await library.remove(2, [9]);
    final left = await library.page(within: const Within(saved: true));
    expect(left.map((s) => s.uniqueId), ['u1-1']);
    expect(
      (await library.page()).map((s) => s.uniqueId),
      isNot(contains('u1-2')),
    );
    await downloads.remove(['u1-1']);
    expect(
      (await library.page()).map((s) => s.uniqueId),
      isNot(contains('u1-1')),
    );
  });

  test('disconnecting does not wait', () async {
    client.online = false;
    downloads.start(client);
    await downloads.add([song(1)]);
    await until(() async => client.loads.isNotEmpty);
    downloads.stop();
    await until(() async => downloads.now.value == null);
    expect(await states(), {'u1-1': SaveState.waiting});
  });

  group('in the music folder', () {
    late Directory music;
    late List<String> changed;
    String? allowed;
    late bool yes;

    Downloads outside() => Downloads(
      library,
      '${folder.path}/songs',
      shared: ({bool ask = false}) async => ask && yes ? music.path : allowed,
      changed: changed.add,
      tick: const Duration(milliseconds: 2),
      stall: const Duration(milliseconds: 60),
      rest: const Duration(milliseconds: 40),
      patience: const Duration(milliseconds: 20),
    );
    List<String> there() => [
      if (music.existsSync())
        for (final file in music.listSync()) file.uri.pathSegments.last,
    ]..sort();

    setUp(() async {
      await downloads.close();
      music = Directory('${folder.path}/Music/Gramix');
      allowed = music.path;
      changed = [];
      yes = true;
      await library.save([
        song(1, title: 'Afterglow', artist: 'Raha'),
        song(2, title: 'AC/DC: "Live"?', artist: ''),
        song(3, title: 'Afterglow', artist: 'Raha'),
      ]);
      downloads = outside();
    });

    test('songs get the name of the song', () async {
      downloads.start(client);
      await downloads.add([song(1), song(2)]);
      await until(() async => await saved(1) && await saved(2));
      expect(there(), ['AC DC Live.mp3', 'Raha - Afterglow.mp3']);
      final file = await downloads.song(song(1));
      expect(file!.path, '${music.path}/Raha - Afterglow.mp3');
      expect(await file.readAsString(), 'song 1');
      expect(changed.toSet(), {
        '${music.path}/Raha - Afterglow.mp3',
        '${music.path}/AC DC Live.mp3',
      });
    });

    test('the cover stays with us', () async {
      client.cover = Completer()..complete();
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() async => await downloads.cover(song(1)) != null);
      expect(there(), ['Raha - Afterglow.mp3']);
      expect(
        (await downloads.cover(song(1)))!.path,
        '${folder.path}/songs/u1-1.jpg',
      );
    });

    test('two songs with one name both fit', () async {
      music.createSync(recursive: true);
      File('${music.path}/Raha - Afterglow.mp3').writeAsStringSync('yours');
      downloads.start(client);
      await downloads.add([song(1), song(3)]);
      await until(() async => await saved(1) && await saved(3));
      expect(there(), [
        'Raha - Afterglow (2).mp3',
        'Raha - Afterglow (3).mp3',
        'Raha - Afterglow.mp3',
      ]);
      expect(
        File('${music.path}/Raha - Afterglow.mp3').readAsStringSync(),
        'yours',
      );
    });

    test('a song that is there from an earlier account is used', () async {
      music.createSync(recursive: true);
      File('${music.path}/Raha - Afterglow.mp3').writeAsStringSync('song 1');
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      expect(there(), ['Raha - Afterglow.mp3']);
    });

    test('a song from before a new install is left alone', () async {
      music.createSync(recursive: true);
      final old = File('${music.path}/Raha - Afterglow.mp3')
        ..writeAsStringSync('song 1');
      // Android can show a file without letting us read it.
      Process.runSync('chmod', ['000', old.path]);
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      final file = await downloads.song(song(1));
      expect(file!.path, '${music.path}/Raha - Afterglow (2).mp3');
      expect(file.readAsStringSync(), 'song 1');
    });

    test('removing a download takes it out of the folder', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.remove(['u1-1']);
      expect(there(), isEmpty);
      expect(changed, hasLength(2));
    });

    test('a file you deleted yourself is not loaded again', () async {
      downloads.start(client);
      await downloads.add([song(1), song(2)]);
      await until(() async => await saved(1) && await saved(2));
      File('${music.path}/Raha - Afterglow.mp3').deleteSync();
      expect(await downloads.song(song(1)), isNull);
      await until(() async => (await states()).length == 1);
      await downloads.close();
      music.deleteSync(recursive: true);
      downloads = outside();
      await downloads.ready;
      expect(await states(), isEmpty);
    });

    test('after a restore the songs are loaded again', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      music.deleteSync(recursive: true);
      Directory('${folder.path}/songs').deleteSync(recursive: true);
      downloads = outside();
      await downloads.ready;
      expect(await states(), {'u1-1': SaveState.waiting});
    });

    test('a folder we may not see says nothing about the songs', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      allowed = null;
      downloads = outside();
      expect(await downloads.song(song(1)), isNull);
      expect(await states(), {'u1-1': SaveState.done});
      expect(there(), hasLength(1));
    });

    test('songs from before move there, but not while one is used', () async {
      await downloads.close();
      downloads = open()..start(client);
      await downloads.add([song(1), song(2)]);
      await until(() async => await saved(1) && await saved(2));
      await downloads.close();
      allowed = null;
      downloads = outside();
      final used = await downloads.song(song(2));
      // On an old Android, asking for the folder moves them.
      await downloads.add([song(1)]);
      await until(() async => there().isNotEmpty);
      await downloads.close();
      expect(there(), ['Raha - Afterglow.mp3']);
      expect(File('${folder.path}/songs/u1-1.mp3').existsSync(), isFalse);
      expect(used!.readAsStringSync(), 'song 2');
      allowed = music.path;
      downloads = outside();
      await until(() async => there().length == 2);
      await downloads.close();
      expect(there(), ['AC DC Live.mp3', 'Raha - Afterglow.mp3']);
      expect(await states(), {'u1-1': SaveState.done, 'u1-2': SaveState.done});
    });

    test('a song that is removed while it moves stays away', () async {
      await downloads.close();
      downloads = open()..start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      final noting = library.noting = Completer();
      final before = library.notes;
      allowed = music.path;
      downloads = outside();
      await until(() async => library.notes > before);
      final removing = downloads.remove(['u1-1']);
      await pumpEventQueue();
      noting.complete();
      await removing;
      await downloads.close();
      expect(downloads.has(song(1)), isFalse);
      expect(there(), isEmpty);
      expect(await states(), isEmpty);
    });

    test('a folder that takes no files is no reason to fail', () async {
      File('${folder.path}/Music').writeAsStringSync('in the way');
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      expect(
        (await downloads.song(song(1)))!.path,
        '${folder.path}/songs/u1-1.mp3',
      );
    });

    test('half a copy there is cleaned up, and your files stay', () async {
      await downloads.close();
      music.createSync(recursive: true);
      File('${music.path}/.gramix-copy-123.mp3').writeAsStringSync('so');
      File('${music.path}/.gramix-notes.txt').writeAsStringSync('mine');
      File('${music.path}/mine.mp3').writeAsStringSync('mine');
      downloads = outside();
      await downloads.ready;
      expect(there(), ['.gramix-notes.txt', 'mine.mp3']);
    });

    test('your own file is never taken for a download', () async {
      music.createSync(recursive: true);
      final mine = File('${music.path}/Raha - Afterglow.mp3')
        ..writeAsStringSync('SONG 1');
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      expect(
        (await downloads.song(song(1)))!.path,
        '${music.path}/Raha - Afterglow (2).mp3',
      );
      await downloads.remove(['u1-1']);
      expect(there(), ['Raha - Afterglow.mp3']);
      expect(mine.readAsStringSync(), 'SONG 1');
    });

    test('a file you put in the place of a download is yours', () async {
      downloads.start(client);
      await downloads.add([song(1), song(2)]);
      await until(() async => await saved(1) && await saved(2));
      final one = File('${music.path}/Raha - Afterglow.mp3')
        ..writeAsStringSync('another recording');
      final two = File('${music.path}/AC DC Live.mp3')
        ..writeAsStringSync('another recording');
      expect(await downloads.song(song(1)), isNull);
      expect(downloads.has(song(1)), isFalse);
      await downloads.remove(['u1-2']);
      expect(await states(), isEmpty);
      expect(one.existsSync() && two.existsSync(), isTrue);
    });

    test('the same after a restart', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      File(
        '${music.path}/Raha - Afterglow.mp3',
      ).writeAsStringSync('another recording');
      downloads = outside();
      await downloads.remove(['u1-1']);
      expect(there(), ['Raha - Afterglow.mp3']);
    });

    test('an old download that was there already can be removed', () async {
      allowed = null;
      yes = false;
      await downloads.close();
      downloads = outside()..start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      music.createSync(recursive: true);
      File('${music.path}/Raha - Afterglow.mp3').writeAsStringSync('song 1');
      allowed = music.path;
      downloads = outside();
      await until(
        () async =>
            (await library.savedFiles())['u1-1']!.name.startsWith('shared/'),
      );
      expect(there(), ['Raha - Afterglow.mp3']);
      await downloads.remove(['u1-1']);
      expect(there(), isEmpty);
    });

    test('cancelling keeps a file that was there before', () async {
      music.createSync(recursive: true);
      File('${music.path}/Raha - Afterglow.mp3').writeAsStringSync('song 1');
      final noted = library.noting = Completer();
      client.played(1);
      downloads.start(client);
      final adding = downloads.add([song(1)]);
      await until(() async => library.notes > 0);
      await downloads.remove(['u1-1']);
      noted.complete();
      await adding;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(there(), ['Raha - Afterglow.mp3']);
      expect(downloads.has(song(1)), isFalse);
      library.noting = null;
    });

    test('a song that is removed and saved again at once is there', () async {
      downloads.start(client);
      final all = [for (var i = 1; i < 5; i++) song(i)];
      await downloads.add(all);
      await until(() async => await saved(4) && await saved(1));
      for (var i = 0; i < 5; i++) {
        final removing = downloads.remove([for (final s in all) s.uniqueId]);
        await downloads.add([song(4)]);
        await removing;
        await until(() => saved(4));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(await downloads.song(song(4)), isNotNull);
        await downloads.add(all);
        await until(
          () async => await saved(1) && await saved(2) && await saved(3),
        );
      }
    });

    test('deleted by you after a late permission is deleted, too', () async {
      allowed = null;
      await downloads.close();
      downloads = outside()..start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      expect(there(), ['Raha - Afterglow.mp3']);
      await downloads.close();
      music.listSync().single.deleteSync();
      allowed = music.path;
      downloads = outside();
      await downloads.ready;
      expect(await states(), isEmpty);
    });

    test('a file we may not delete stays on the list', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      allowed = null;
      yes = false;
      downloads = outside();
      await downloads.remove(['u1-1']);
      expect(await states(), {'u1-1': SaveState.done});
      expect(downloads.keepsFiles, isTrue);
      expect(there(), hasLength(1));
    });

    test('a download goes too when the folder was closed to us', () async {
      downloads.start(client);
      await downloads.add([song(1)]);
      await until(() => saved(1));
      await downloads.close();
      allowed = null;
      downloads = outside();
      await downloads.remove(['u1-1']);
      expect(there(), isEmpty);
    });
  });
}
