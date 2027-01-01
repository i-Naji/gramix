import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/playback/samples.dart';
import 'package:just_audio/just_audio.dart';

import 'fake_player.dart';

void main() {
  late ControlledPlayer player;
  late List<ControlledPlayer> players;
  late Playback audio;
  late Shelf shelf;

  ControlledPlayer create() {
    if (players.isNotEmpty) player = ControlledPlayer()..loads = player.loads;
    players.add(player);
    return player;
  }

  setUp(() {
    player = ControlledPlayer();
    players = [];
    audio = Playback(createPlayer: create);
    shelf = Shelf();
  });
  tearDown(() => audio.stop());

  Future<void> settle() => pumpEventQueue(times: 60);
  Future<void> start(String names, {int at = 0}) async {
    await audio.playAll(shelf.songs(names), start: at);
    await settle();
  }

  String? title() => audio.mediaItem.value?.title;
  String? inQueue() => audio.playQueue.value.current?.item.song.title;
  int id(String name) => audio.playQueue.value.entries
      .firstWhere((e) => e.item.song.title == name)
      .id;

  /// Asks the local server for the current song like a player would.
  Future<void> fetchCurrent() async {
    final uri = (player.sources[player.index] as UriAudioSource).uri;
    final client = HttpClient();
    final response = await (await client.getUrl(uri)).close();
    await response.drain<void>();
    client.close(force: true);
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; !done() && i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  group('loading', () {
    test('plays the tapped song and lines up the next', () async {
      await start('ABC', at: 1);
      expect(player.names, ['B', 'C']);
      expect(player.playing, isTrue);
      expect(title(), 'B');
      expect(audio.loading.value, isFalse);
    });

    test('only the last of three quick taps plays', () async {
      final slow = [Completer<Duration?>(), Completer<Duration?>()];
      player.loads.addAll(slow);
      final a = audio.playAll(shelf.songs('A'));
      await settle();
      final b = audio.playAll(shelf.songs('B'));
      await settle();
      final c = audio.playAll(shelf.songs('C'));
      await Future.wait([a, b, c]);
      slow[0].completeError(PlayerException(1, 'stale', 0));
      slow[1].complete(null);
      await settle();
      expect(title(), 'C');
      expect(audio.error.value, isNull);
      expect(audio.loading.value, isFalse);
      expect(shelf.last('A').closed, isTrue);
      expect(shelf.last('B').closed, isTrue);
      expect(shelf.last('C').closed, isFalse);
    });

    test('a load that never answers does not hold up the next tap', () async {
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      await start('B');
      expect((title(), player.playing), ('B', true));
      expect(players.length, 2);
      expect(players.first.disposed, isTrue);
      await start('C');
      expect(players.length, 2);
    });

    test('the old song is kept until the new one is there', () async {
      shelf.onDisk = false;
      await start('A');
      final slow = Completer<Duration?>();
      player.loads.add(slow);
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      expect(shelf.last('A').closed, isFalse);
      await fetchCurrent();
      expect(shelf.last('A').closed, isTrue);
      slow.complete(null);
    });

    test('the old song is silent while the new one loads', () async {
      await start('A');
      final slow = Completer<Duration?>();
      player.loads.add(slow);
      unawaited(audio.playAll(shelf.songs('B')));
      expect((player.volume, player.playing), (0, true));
      await settle();
      expect(player.volume, 0);
      slow.complete(null);
      await settle();
      expect((title(), player.volume, player.playing), ('B', 1, true));
    });

    test('a stopped load leaves the next song its sound', () async {
      await start('A');
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      await audio.cancelLoading();
      expect(player.playing, isFalse);
      player.playing = true;
      await settle();
      expect(player.playing, isFalse);
      await audio.play();
      await settle();
      expect((title(), player.volume, player.playing), ('B', 1, true));
    });

    test('a phone call during a load holds back the new song', () async {
      await start('A');
      final slow = Completer<Duration?>();
      player.loads.add(slow);
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      player.playing = false;
      await settle();
      expect(audio.playbackState.value.playing, isFalse);
      slow.complete(null);
      await settle();
      expect((title(), player.playing), ('B', false));
    });

    test('a tap right after a pause still plays', () async {
      await start('A');
      unawaited(audio.pause());
      await start('B');
      expect((title(), player.playing), ('B', true));
    });

    test('stop while loading ignores the late answer', () async {
      final slow = Completer<Duration?>();
      player.loads.add(slow);
      final wait = audio.playAll(shelf.songs('A'));
      await settle();
      await audio.stop();
      await wait.timeout(const Duration(seconds: 1));
      slow.complete(null);
      await settle();
      expect(players.first.count('play'), 0);
      expect(players.first.disposed, isTrue);
      expect(title(), isNull);
      expect(audio.playQueue.value.current, isNull);
      expect(shelf.last('A').closed, isTrue);
    });

    test('pause while loading is respected', () async {
      final slow = Completer<Duration?>();
      player.loads.add(slow);
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      await audio.pause();
      slow.complete(null);
      await settle();
      expect(player.playing, isFalse);
      await audio.play();
      expect(player.playing, isTrue);
    });
  });

  group('moving on', () {
    test('the next song starts without loading again', () async {
      await start('ABC');
      player.runOn();
      await settle();
      expect((title(), inQueue()), ('B', 'B'));
      expect(player.count('set'), 1);
      expect(player.names, ['A', 'B', 'C']);
      expect(shelf.last('B').priority, 32);
    });

    test('old songs are let go after two more', () async {
      await start('ABCD');
      player.runOn();
      await settle();
      expect(shelf.last('A').closed, isFalse);
      player.runOn();
      await settle();
      expect(shelf.last('A').closed, isTrue);
      expect(shelf.last('B').closed, isFalse);
    });

    test('next uses the song that is already lined up', () async {
      await start('ABC');
      await audio.skipToNext();
      await settle();
      expect(title(), 'B');
      expect(player.count('set'), 1);
      expect(player.log, contains('seek 0 1'));
    });

    test('previous restarts after three seconds, goes back before', () async {
      await start('ABC', at: 1);
      player.position = const Duration(seconds: 4);
      await audio.skipToPrevious();
      expect((title(), player.position), ('B', Duration.zero));
      player.position = const Duration(seconds: 2);
      await audio.skipToPrevious();
      await settle();
      expect(title(), 'A');
      expect(player.names, ['A', 'B']);
    });

    test('the last song ends in pause, and play starts it again', () async {
      await start('A');
      player.emit(ProcessingState.completed);
      await settle();
      expect(player.playing, isFalse);
      expect(title(), 'A');
      await audio.play();
      expect(player.log.sublist(player.log.length - 2), ['seek 0 0', 'play']);
    });

    test('a song that was not lined up in time still plays', () async {
      await start('A');
      final late = Completer<Duration?>();
      player.loads.add(late);
      unawaited(audio.addLast(shelf.song('B')));
      player.emit(ProcessingState.completed);
      late.complete(null);
      await settle();
      expect(title(), 'B');
      expect(player.playing, isTrue);
    });
  });

  group('editing the queue', () {
    test('never touches the song that is playing', () async {
      await start('ABCD');
      player.log.clear();
      await audio.playNext(shelf.song('X'));
      await audio.addLast(shelf.song('Y'));
      await audio.moveEntry(4, 2);
      await audio.removeEntry(id('B'));
      await settle();
      expect(player.log.where((e) => !e.startsWith(RegExp('add|remove'))), []);
      expect(title(), 'A');
    });

    test('songs added by hand stay when another list starts', () async {
      await start('ABC');
      await audio.addLast(shelf.song('X'));
      await audio.addLast(shelf.song('Y'));
      await audio.playAll(shelf.songs('KLM'), start: 1);
      await settle();
      expect(
        [for (final e in audio.playQueue.value.entries) e.item.song.title],
        ['K', 'L', 'X', 'Y', 'M'],
      );
      expect(player.names, ['L', 'X']);
    });

    test('play next replaces only what follows', () async {
      await start('ABC');
      player.log.clear();
      await audio.playNext(shelf.song('X'));
      await settle();
      expect(player.log, ['remove 1-2', 'add X']);
      expect(player.names, ['A', 'X']);
      // It is opened again, as the one after that.
      expect(
        [
          for (final b in shelf.opened)
            if (b.name == 'B') b.closed,
        ],
        [true, false],
      );
    });

    test('adding a second song leaves the lined up one alone', () async {
      await start('ABC');
      await audio.addLast(shelf.song('X'));
      await settle();
      expect(player.names, ['A', 'X']);
      player.log.clear();
      await audio.addLast(shelf.song('Y'));
      await settle();
      expect(player.log, isEmpty);
    });

    test('repeat one lines up the same song again', () async {
      await start('AB');
      await audio.setRepeatMode(AudioServiceRepeatMode.one);
      await settle();
      expect(player.names, ['A', 'A']);
      player.runOn();
      await settle();
      expect((title(), inQueue()), ('A', 'A'));
      expect(player.names, ['A', 'A', 'A']);
      expect(audio.playbackState.value.repeatMode, AudioServiceRepeatMode.one);
    });

    test('shuffle keeps the current song', () async {
      await start('ABCDEF', at: 2);
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await settle();
      expect(inQueue(), 'C');
      expect(audio.playQueue.value.shuffled, isTrue);
      expect(player.names, [
        'C',
        audio.playQueue.value.upNext!.item.song.title,
      ]);
    });

    test('removing the current song plays the one after it', () async {
      await start('ABC');
      await audio.removeEntry(id('A'));
      await settle();
      expect(title(), 'B');
      expect(player.playing, isTrue);
    });

    test('removing the only song stops', () async {
      await start('A');
      await audio.removeEntry(id('A'));
      expect(title(), isNull);
    });

    test('a new list keeps repeat on', () async {
      await start('AB');
      await audio.setRepeatMode(AudioServiceRepeatMode.all);
      await start('CD', at: 1);
      expect(player.names, ['D', 'C']);
    });
  });

  group('speed', () {
    test('stays for the next songs and a new native player', () async {
      await start('AB');
      await audio.setSpeed(1.5);
      expect(player.speed, 1.5);
      expect(audio.playbackState.value.speed, 1.5);
      player.loads = [Completer(), Completer()];
      unawaited(audio.playAll(shelf.songs('C')));
      await settle();
      unawaited(audio.playAll(shelf.songs('D')));
      await settle();
      expect(players.length, greaterThan(1));
      expect(player.speed, 1.5);
    });
  });

  group('a long list', () {
    late List<({String after, bool shuffled, bool backwards})> asked;
    late Map<String, String> answers;
    Completer<void>? wait;
    Future<List<Playable>> source(
      Song after, {
      required bool shuffled,
      required bool backwards,
    }) async {
      asked.add((after: after.title, shuffled: shuffled, backwards: backwards));
      await wait?.future;
      return shelf.songs(answers.remove(after.title) ?? '');
    }

    String queue() =>
        audio.playQueue.value.entries.map((e) => e.item.song.title).join();
    Future<void> open(String names, {bool shuffle = false}) async {
      await audio.playAll(shelf.songs(names), source: source, shuffle: shuffle);
      await settle();
    }

    setUp(() {
      wait = null;
      asked = [];
      answers = {};
    });

    test('goes on by itself, and stops asking at its end', () async {
      answers = {'B': 'CD', 'D': 'E'};
      await open('AB');
      expect(queue(), 'ABCDE');
      expect(asked.map((a) => a.after), ['B', 'D', 'E']);
      await audio.skipToNext();
      await settle();
      expect(asked, hasLength(3));
    });

    test('a song you added is not the place to go on from', () async {
      answers = {'B': 'CD', 'D': ''};
      await open('ABC', shuffle: false);
      await audio.skipToNext();
      await audio.playNext(shelf.song('X'));
      await audio.skipToNext();
      await settle();
      expect(inQueue(), 'X');
      asked.clear();
      answers = {'B': 'CD', 'D': ''};
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await audio.setShuffleMode(AudioServiceShuffleMode.none);
      await settle();
      expect(asked.firstWhere((a) => !a.shuffled).after, 'B');
      expect(queue(), endsWith('XCD'));
    });

    test('nor is it later, once the list was shuffled', () async {
      answers = {'C': '', 'D': ''};
      await open('ABCD');
      await audio.playNext(shelf.song('X'));
      await audio.skipToNext();
      await audio.skipToNext();
      await settle();
      expect(inQueue(), 'B');
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await audio.jumpTo(id('X'));
      await settle();
      asked.clear();
      await audio.setShuffleMode(AudioServiceShuffleMode.none);
      await settle();
      expect(asked.firstWhere((a) => !a.shuffled).after, 'B');
    });

    test('a second shuffle still knows the songs before', () async {
      answers = {'B': '', 'D': ''};
      await open('ABCD');
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await audio.jumpTo(id('B'));
      await settle();
      answers = {'B': 'CD', 'D': ''};
      await audio.setShuffleMode(AudioServiceShuffleMode.none);
      await settle();
      await audio.jumpTo(id('A'));
      await settle();
      asked.clear();
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await settle();
      await audio.setShuffleMode(AudioServiceShuffleMode.none);
      await settle();
      expect(asked.lastWhere((a) => !a.shuffled).after, 'A');
    });

    test('nor is a song of the list that you put back by hand', () async {
      answers = {'D': ''};
      await open('ABCD');
      await audio.removeEntry(id('D'));
      await audio.playNext(shelf.song('D'));
      await audio.skipToNext();
      await audio.skipToNext();
      await settle();
      expect(inQueue(), 'B');
      await audio.setShuffleMode(AudioServiceShuffleMode.all);
      await audio.jumpTo(id('D'));
      await settle();
      asked.clear();
      await audio.setShuffleMode(AudioServiceShuffleMode.none);
      await settle();
      expect(asked.firstWhere((a) => !a.shuffled).after, 'B');
    });

    test('songs that come by again are left out', () async {
      answers = {'B': 'AC', 'C': 'AB', 'D': 'E'};
      await open('AB');
      expect(queue(), 'ABC');
      expect(asked.map((a) => a.after), ['B', 'C', 'B']);
      answers = {'D': 'C', 'C': 'B', 'B': 'A'};
      await audio.playAll(shelf.songs('ABCD'), start: 3, source: source);
      await settle();
      answers = {'D': 'C', 'C': 'B', 'B': 'A'};
      await audio.reverse();
      await settle();
      expect(queue(), endsWith('DCBA'));
    });

    test('goes past any number of old answers', () async {
      answers = {'E': 'A', 'A': 'B', 'B': 'C', 'C': 'D', 'D': 'F'};
      await open('ABCDE');
      expect(queue(), 'ABCDEF');
    });

    test('the song that plays is not in its own rest', () async {
      await audio.playAll(shelf.songs('ABC'), start: 1, source: source);
      await settle();
      answers = {'B': 'BA'};
      await audio.reverse();
      await settle();
      expect(queue(), 'ABA');
    });

    test('goes on after its own last song, not after an added one', () async {
      await open('AB');
      asked.clear();
      await audio.playAll(
        shelf.songs('ABCDEFGHIJKLMNOPQRSTUVWXYZ'),
        source: source,
      );
      await audio.addLast(shelf.song('1'));
      await audio.jumpTo(id('H'));
      await settle();
      expect(asked.first.after, 'Z');
    });

    test('a shuffled one does not repeat what is in the queue', () async {
      answers = {'A': 'BAC'};
      await open('A', shuffle: true);
      expect(queue(), 'ABC');
      expect(asked.first.shuffled, isTrue);
    });

    test('songs added by hand survive a new order', () async {
      await open('C', shuffle: true);
      await audio.playNext(shelf.song('1'));
      await audio.addLast(shelf.song('2'));
      await settle();
      answers = {'C': 'DE'};
      await audio.setShuffleMode(.none);
      await settle();
      expect(queue(), 'C12DE');
      answers = {'C': 'BA'};
      await audio.reverse();
      await settle();
      expect(queue(), 'C12BA');
    });

    test('a new order that comes late fits the song that plays', () async {
      await open('BCD');
      wait = Completer();
      answers = {'B': 'A', 'C': 'BA'};
      unawaited(audio.reverse());
      await settle();
      await audio.skipToNext();
      wait!.complete();
      await settle();
      expect(queue(), 'BCBA');
    });

    test('repeat all keeps the start of a long list', () async {
      final many = String.fromCharCodes([
        for (var i = 0; i < 300; i++) 0x4e00 + i,
      ]);
      await audio.setRepeatMode(.all);
      answers = {many[299]: 'AB'};
      await audio.playAll(shelf.songs(many), start: 290, source: source);
      await settle();
      expect(queue(), '${many}AB');
    });

    test('a shuffled one never brings back what it dropped', () async {
      final many = String.fromCharCodes([
        for (var i = 0; i < 300; i++) 0x4e00 + i,
      ]);
      answers = {many[299]: 'A', 'A': '${many[0]}B'};
      await audio.playAll(shelf.songs(many), shuffle: true, source: source);
      await audio.jumpTo(audio.playQueue.value.entries[285].id);
      await settle();
      expect(queue(), isNot(contains(many[0])));
      expect(queue(), endsWith('B'));
    });

    test('shuffle asks again after an answer without news', () async {
      await open('ABC', shuffle: true);
      answers = {'C': 'D'};
      await audio.skipToNext();
      await settle();
      expect(queue(), hasLength(4));
    });

    test('a mix from Telegram stops asking at its end', () async {
      answers = {'B': 'CD'};
      await audio.playAll(
        shelf.songs('AB'),
        source: source,
        shuffle: true,
        list: const SongList.tag('x'),
      );
      await settle();
      final before = asked.length;
      expect(queue(), hasLength(4));
      for (var i = 0; i < 3; i++) {
        await audio.skipToNext();
        await settle();
      }
      expect(asked.length, lessThanOrEqualTo(before + 1));
    });

    test('shuffle works after a list that has no more', () async {
      await open('A');
      await audio.reverse();
      await settle();
      answers = {'A': 'B'};
      await audio.setShuffleMode(.all);
      await settle();
      expect(queue(), 'AB');
    });

    test('stays empty after clear', () async {
      await open('AB');
      answers = {'B': 'C', 'A': 'C'};
      await audio.clearNext();
      await settle();
      expect(queue(), 'A');
    });

    test('turned around, it goes the other way from this song', () async {
      await open('CD');
      answers = {'C': 'BA'};
      await audio.reverse();
      await settle();
      expect(queue(), 'CBA');
      expect(asked.firstWhere((a) => a.backwards).after, 'C');
      expect(player.count('set'), 1);
    });

    test('shuffle off goes on in order from this song', () async {
      await open('C', shuffle: true);
      answers = {'C': 'DE'};
      await audio.setShuffleMode(.none);
      await settle();
      expect(queue(), 'CDE');
      expect(audio.playQueue.value.shuffled, isFalse);
    });
  });

  test('a list of its own is turned around in place', () async {
    await start('ABC', at: 1);
    await audio.reverse();
    await settle();
    expect(player.names.last, 'A');
    expect(inQueue(), 'B');
  });

  test('a time in a caption starts its song there', () async {
    await start('AB');
    await audio.playAt(shelf.song('A'), const Duration(seconds: 30));
    expect(player.position.inSeconds, 30);
    expect(player.count('set'), 1);
    await audio.playAt(shelf.song('C'), const Duration(seconds: 50));
    await settle();
    expect(title(), 'C');
    expect(player.position.inSeconds, 50);
    expect(audio.playQueue.value.skipNext()?.current?.item.song.title, 'B');
  });

  test('a jump while the song loads is not lost', () async {
    player.loads = [Completer()];
    final load = player.loads.first;
    unawaited(audio.playAll(shelf.songs('A')));
    await settle();
    await audio.seek(const Duration(seconds: 33));
    expect(audio.position.inSeconds, 33);
    load.complete(null);
    await settle();
    expect(player.position.inSeconds, 33);
  });

  test('a closed player comes back with its shuffle and its list', () async {
    final asked = <bool>[];
    await audio.playAll(
      shelf.songs('ABC'),
      shuffle: true,
      source: (after, {required shuffled, required backwards}) async {
        asked.add(shuffled);
        return const [];
      },
    );
    await settle();
    player.position = const Duration(seconds: 31);
    final old = audio.closed!;
    await audio.stop();
    expect(audio.closed, isNull);
    asked.clear();
    audio.bringBack(old);
    await settle();
    expect(audio.playQueue.value.shuffled, isTrue);
    expect(audio.place.inSeconds, 31);
    expect(asked, contains(true));
    expect(player.playing, isFalse);
  });

  test(
    'a cleared queue comes back with its list, on the song of now',
    () async {
      var asked = 0;
      await audio.playAll(
        shelf.songs('ABCD'),
        source: (after, {required shuffled, required backwards}) async {
          asked++;
          return const [];
        },
      );
      await settle();
      final old = audio.closed!;
      await audio.skipToNext();
      await settle();
      await audio.clearNext();
      expect(audio.playQueue.value.skipNext(), isNull);
      asked = 0;
      audio.putBack(old);
      await settle();
      expect((title(), asked), ('B', 1));
      expect(
        [for (final e in audio.playQueue.value.entries) e.item.song.title],
        ['A', 'B', 'C', 'D'],
      );
      expect(player.playing, isTrue);
    },
  );

  test('undo leaves another list and a new shuffle alone', () async {
    await start('ABC');
    final old = audio.closed!;
    await audio.clearNext();
    await audio.setShuffleMode(AudioServiceShuffleMode.all);
    audio.putBack(old);
    expect(audio.playQueue.value.shuffled, isTrue);
    expect(audio.playQueue.value.entries, hasLength(1));
    await start('XYZ');
    audio.putBack(old);
    expect(title(), 'X');
    expect(audio.playQueue.value.entries.last.item.song.title, isNot('C'));
  });

  test('headphones that go during a load hold back the song', () async {
    final slow = Completer<Duration?>();
    player.loads.add(slow);
    unawaited(audio.playAll(shelf.songs('A')));
    await settle();
    audio.quiet();
    slow.complete(null);
    await settle();
    expect(player.playing, isFalse);
    await audio.play();
    audio.quiet();
    expect(player.playing, isTrue);
  });

  test(
    'a finger that looks for a place does not change the real one',
    () async {
      await start('A');
      audio.scrub(const Duration(seconds: 40));
      expect(audio.place, Duration.zero);
    },
  );

  test('pause during a skip is not undone', () async {
    await start('ABC');
    player.seeking = Completer();
    unawaited(audio.skipToNext());
    await settle();
    await audio.pause();
    player.seeking!.complete();
    await settle();
    expect((title(), player.playing), ('B', false));
  });

  test('headphones that go during a skip hold back the next song', () async {
    await start('ABC');
    player.seeking = Completer();
    unawaited(audio.skipToNext());
    await settle();
    player.playing = false;
    await settle();
    player.seeking!.complete();
    await settle();
    expect((title(), player.playing), ('B', false));
  });

  test('a song that ends during a skip does not skip once more', () async {
    await start('ABC');
    player.seeking = Completer();
    unawaited(audio.skipToNext());
    await settle();
    player.emit(ProcessingState.completed);
    await settle();
    player.seeking!.complete();
    await settle();
    expect((title(), player.playing), ('B', true));
    player.runOn();
    await settle();
    expect(title(), 'C');
  });

  test('pause during a jump in the caption is not undone', () async {
    await start('A');
    player.seeking = Completer();
    unawaited(audio.playAt(shelf.song('A'), const Duration(seconds: 9)));
    await settle();
    await audio.pause();
    player.seeking!.complete();
    await settle();
    expect(player.playing, isFalse);
  });

  test('a late jump leaves the next song alone', () async {
    await start('AB');
    await audio.pause();
    player.seeking = Completer();
    unawaited(audio.playAt(shelf.song('A'), const Duration(seconds: 9)));
    await settle();
    final jump = player.seeking!;
    player.seeking = null;
    await audio.skipToNext();
    jump.completeError(PlayerException(1, 'seek', null));
    await settle();
    expect((title(), audio.error.value), ('B', null));
  });

  test('a late cover never lands on another song', () async {
    final slow = Completer<Uri?>();
    audio.sharpCover = (song, path) =>
        song.title == 'A' ? slow.future : Future.value();
    await start('A');
    shelf.stuck.add('B');
    unawaited(audio.playAll(shelf.songs('B')));
    await settle();
    slow.complete(Uri.file('/sharp/A'));
    await settle();
    expect(title(), 'B');
    expect(audio.mediaItem.value?.artUri, isNull);
  });

  test('the cover inside the file wins over the small one', () async {
    final asked = <String>[];
    audio.sharpCover = (song, path) async {
      asked.add(path);
      return Uri.file('/sharp/${song.title}');
    };
    await start('A');
    expect(asked, ['/music/A']);
    shelf.covers['A']!.complete(Uri.file('/small/A'));
    await settle();
    expect(audio.mediaItem.value?.artUri, Uri.file('/sharp/A'));
  });

  test('scrubbing shows the place without moving the player', () async {
    await start('A');
    audio.scrub(const Duration(seconds: 40));
    expect(audio.position.inSeconds, 40);
    expect(player.count('seek'), 0);
    audio.scrub(null);
    expect(audio.position, Duration.zero);
  });

  group('trouble', () {
    test('a stall keeps the place, and play goes on from there', () async {
      shelf.onDisk = false;
      await start('AB');
      player.position = const Duration(seconds: 90);
      shelf.last('A').failure = const Stalled();
      await fetchCurrent();
      player.fail(at: 0);
      await settle();
      expect(audio.error.value, 'Connection lost. Trying again…');
      expect((title(), audio.loading.value), ('A', true));
      expect(audio.playbackState.value.playing, isTrue);
      await audio.play();
      await settle();
      expect(player.log.lastWhere((e) => e.startsWith('set')), endsWith('90'));
      expect((title(), player.playing), ('A', true));
      expect(audio.error.value, isNull);
    });

    test('a stall with sound left in the buffer waits for it', () async {
      shelf.onDisk = false;
      await start('A');
      shelf.last('A').failure = const Stalled();
      await fetchCurrent();
      await settle();
      expect(audio.error.value, isNull);
      player.emit(ProcessingState.buffering);
      await settle();
      expect(audio.error.value, 'Connection lost. Trying again…');
    });

    group('a lost connection', () {
      late int asked;
      late bool back;

      /// A song that only opens once the connection is back.
      Future<void> lose({
        Duration retry = const Duration(hours: 1),
        Duration giveUp = const Duration(hours: 1),
      }) async {
        await audio.stop();
        audio = Playback(createPlayer: create, retry: retry, giveUp: giveUp);
        asked = 0;
        back = false;
        final song = shelf.song('A');
        await audio.playAll([
          (
            song: song.song,
            open: () {
              asked++;
              return back ? song.open() : throw const Stalled();
            },
            cover: null,
          ),
          shelf.song('B'),
        ]);
        await settle();
        expect((title(), audio.loading.value), ('A', true));
        // It may have been tried again by now.
        expect(asked, greaterThan(0));
      }

      test('is tried again until it is back', () async {
        await lose(retry: const Duration(milliseconds: 10));
        await until(() => asked >= 3);
        expect((title(), audio.loading.value), ('A', true));
        expect(audio.error.value, 'Connection lost. Trying again…');
        back = true;
        await until(() => !audio.loading.value);
        await settle();
        expect((title(), player.playing), ('A', true));
        expect(audio.error.value, isNull);
      });

      test('is tried at once when Telegram is connected', () async {
        await lose();
        back = true;
        audio.online();
        await settle();
        expect((asked, player.playing), (2, true));
        // Later ones change nothing.
        audio.online();
        await settle();
        expect(asked, 2);
      });

      test('does not start the music again much later', () async {
        // The phone slept, and is connected again.
        await lose(giveUp: Duration.zero);
        back = true;
        audio.online();
        await settle();
        expect((asked, player.playing, audio.loading.value), (1, false, false));
        expect(audio.error.value, 'Connection lost. Tap play to continue.');
        await audio.play();
        await settle();
        expect((asked, player.playing, audio.error.value), (2, true, null));
      });

      test('is left alone after a pause, until play is pressed', () async {
        await lose();
        await audio.pause();
        expect(audio.loading.value, isFalse);
        expect(audio.error.value, 'Connection lost. Tap play to continue.');
        back = true;
        audio.online();
        await settle();
        expect((asked, player.playing), (1, false));
        await audio.play();
        await settle();
        expect((asked, player.playing, audio.error.value), (2, true, null));
      });

      test('is forgotten with another song, a cancel or a stop', () async {
        await lose();
        await audio.cancelLoading();
        audio.online();
        await settle();
        expect((asked, audio.loading.value), (1, false));
        await lose();
        await audio.skipToNext();
        audio.online();
        await settle();
        expect((title(), asked, audio.error.value), ('B', 1, null));
        await lose();
        await audio.stop();
        audio.online();
        await settle();
        expect((title(), asked), (null, 1));
      });
    });

    test('a song that does not play is skipped', () async {
      player.loads.add(Completer()..future.ignore());
      final bad = player.loads.single;
      unawaited(audio.playAll(shelf.songs('ABC')));
      await settle();
      bad.completeError(PlayerException(1, 'codec', 0));
      await settle();
      expect(title(), 'B');
      expect(player.playing, isTrue);
      expect(audio.error.value, 'Skipped "A". This phone can\'t play it.');
    });

    group('a refusal by Telegram', () {
      Playable refused(Problem why) => (
        song: shelf.song('A').song,
        open: () async => throw why,
        cover: null,
      );

      test('is not blamed on the phone', () async {
        const why = Problem('Telegram could not send this song.');
        await audio.playAll([refused(why), shelf.song('B')]);
        await settle();
        expect(title(), 'B');
        expect(audio.error.value, 'Skipped "A". ${why.message}');
      });

      test('to answer for a while keeps the song', () async {
        final why = FloodWait(const Duration(seconds: 30));
        await audio.playAll([refused(why), shelf.song('B')]);
        await settle();
        expect((title(), player.playing), ('A', false));
        expect(audio.error.value, why.message);
      });

      test('to be reached keeps the song', () async {
        const why = Unreachable();
        await audio.playAll([refused(why), shelf.song('B')]);
        await settle();
        expect((title(), player.playing), ('A', false));
        expect(audio.error.value, why.message);
      });
    });

    test('no connection keeps the song and its place', () async {
      var connected = false;
      final songs = shelf.songs('AB');
      final a = songs.first;
      audio.restore(
        [
          (
            song: a.song,
            open: () async => connected
                ? await a.open()
                : throw const NoConnection('Proxy unavailable.'),
            cover: null,
          ),
          songs.last,
        ],
        start: 0,
        position: const Duration(seconds: 40),
        repeat: Repeat.off,
      );
      await audio.play();
      await settle();
      expect(audio.error.value, 'Proxy unavailable.');
      expect((title(), player.playing), ('A', false));
      connected = true;
      await audio.play();
      await settle();
      expect(player.log.lastWhere((e) => e.startsWith('set')), endsWith('40'));
    });

    test('three bad songs in a row stop the music', () async {
      for (var i = 0; i < 5; i++) {
        player.loads.add(
          Completer<Duration?>()
            ..future.ignore()
            ..completeError(PlayerException(1, 'codec', 0)),
        );
      }
      await start('ABCDE');
      expect(player.count('set'), 3);
      expect(player.playing, isFalse);
      expect(audio.error.value, contains('"C"'));
      expect(audio.loading.value, isFalse);
    });

    test('a deleted song leaves the queue and the next one plays', () async {
      shelf.gone.add('A');
      await start('ABC');
      expect((title(), player.playing), ('B', true));
      expect(audio.playQueue.value.entries.length, 2);
      expect(audio.error.value, '"A" is no longer on Telegram.');
    });

    test('a deleted song that was alone stays to say so', () async {
      shelf.gone.add('A');
      await start('A');
      expect((title(), player.playing), ('A', false));
      expect(audio.loading.value, isFalse);
      expect(audio.error.value, '"A" is no longer on Telegram.');
    });

    test('with repeat all, the first one follows a deleted last one', () async {
      shelf.gone.add('C');
      await start('ABC', at: 1);
      await audio.setRepeatMode(AudioServiceRepeatMode.all);
      await audio.skipToNext();
      await settle();
      expect((title(), player.playing), ('A', true));
    });

    test('a deleted last song leaves the one before it waiting', () async {
      shelf.gone.add('B');
      await start('AB', at: 1);
      expect((title(), player.playing), ('A', false));
      expect(audio.error.value, '"B" is no longer on Telegram.');
    });

    test('a broken next song waits for its turn', () async {
      await start('ABC');
      player.fail(at: 1);
      await settle();
      expect((title(), player.playing), ('A', true));
      expect(audio.error.value, isNull);
      expect(player.names, ['A']);
    });

    test('a dead local server is replaced, not blamed on the song', () async {
      final servers = <RangeServer>[];
      audio = Playback(
        createPlayer: create,
        openServer: () async {
          servers.add(await RangeServer.open());
          return servers.last;
        },
      );
      shelf.onDisk = false;
      await start('AB');
      player.position = const Duration(seconds: 50);
      await servers.single.close();
      player.fail(at: 0);
      await until(() => player.count('set') == 2);
      await settle();
      expect(servers.length, 2);
      expect((title(), player.playing), ('A', true));
      expect(player.position.inSeconds, 50);
      expect(audio.error.value, isNull);
    });
  });

  group('the next songs', () {
    bool opened(String name) => shelf.opened.any((b) => b.name == name);

    setUp(() => shelf.onDisk = false);

    test('load once the current one is far enough ahead', () async {
      await start('ABCD');
      final a = shelf.last('A'), b = shelf.last('B');
      expect((a.priority, b.priority), (32, 16));
      a.loaded.value = 0.1;
      expect(b.prefetches, 0);
      a.loaded.value = 0.2;
      expect(audio.loaded.value, 0.2);
      expect((b.prefetches, b.asked), (1, b.length));
      // The third one waits for both.
      b.loaded.value = 1;
      await settle();
      expect(opened('C'), isFalse);
      a.loaded.value = 0.9;
      a.loaded.value = 1;
      await settle();
      final c = shelf.last('C');
      expect((c.priority, c.prefetches, b.prefetches), (8, 1, 1));
      expect(opened('D'), isFalse);
    });

    test('of another list are not mistaken for these', () async {
      await start('ABC');
      shelf.last('A').loaded.value = 1;
      shelf.last('B').loaded.value = 1;
      await settle();
      final c = shelf.last('C');
      expect(c.closed, isFalse);
      await start('XYZ', at: 2);
      expect((title(), opened('Z'), c.closed), ('Z', true, true));
    });

    test('that open too late are closed', () async {
      final late = Completer<FakeBytes>(), c = shelf.song('C');
      await audio.playAll([
        ...shelf.songs('AB'),
        (song: c.song, open: () => late.future, cover: null),
      ]);
      await settle();
      shelf.last('A').loaded.value = 1;
      shelf.last('B').loaded.value = 1;
      await settle();
      await start('XYZ');
      shelf.last('X').loaded.value = 1;
      shelf.last('Y').loaded.value = 1;
      await settle();
      final old = FakeBytes('C', onDisk: false);
      late.complete(old);
      await settle();
      expect((old.closed, shelf.last('Z').closed), (true, false));
    });

    test('are gone on with when their turn comes', () async {
      await start('ABCD');
      shelf.last('A').loaded.value = 1;
      shelf.last('B').loaded.value = 1;
      await settle();
      final c = shelf.last('C');
      await audio.skipToNext();
      await settle();
      expect(title(), 'B');
      expect(shelf.opened.where((x) => x.name == 'C'), [c]);
      expect((c.closed, c.priority, c.asked), (false, 16, c.length));
    });

    test('are let go when others come', () async {
      await start('ABCD');
      shelf.last('A').loaded.value = 1;
      shelf.last('B').loaded.value = 1;
      await settle();
      final c = shelf.last('C');
      await audio.removeEntry(id('C'));
      await settle();
      expect(c.closed, isTrue);
      final d = shelf.last('D');
      expect(d.closed, isFalse);
      await audio.stop();
      expect(d.closed, isTrue);
    });

    test('are not loaded when they are only passed by', () async {
      await start('ABCDE');
      await audio.skipToNext();
      await settle();
      // The first skip is for real, the ones right after it are on the way.
      for (var i = 0; i < 3; i++) {
        unawaited(audio.skipToNext());
        await settle();
      }
      expect(title(), 'E');
      expect(player.count('set'), 1);
      await until(() => !audio.loading.value);
      expect((title(), player.count('set')), ('E', 2));
      for (final name in ['C', 'D']) {
        final all = shelf.opened.where((b) => b.name == name);
        expect(all.map((b) => (b.closed, b.prefetches)).toSet(), {(true, 0)});
      }
    });

    test('that are on the phone play at once after quick skips', () async {
      shelf.onDisk = true;
      await start('ABCD');
      await audio.skipToNext();
      await settle();
      await audio.skipToNext();
      await settle();
      expect((title(), audio.loading.value), ('C', false));
      expect(player.log, contains('seek 0 2'));
    });

    test('are not opened again when a short queue repeats', () async {
      await start('AB');
      await audio.customAction('repeat');
      shelf.last('A').loaded.value = 1;
      shelf.last('B').loaded.value = 1;
      await settle();
      expect(shelf.opened.where((x) => x.name == 'A').length, 1);
    });
  });

  group('lock screen', () {
    test('shows previous, play or pause, and next', () async {
      await start('AB');
      final state = audio.playbackState.value;
      expect(state.controls, [
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.skipToNext,
        isA<MediaControl>().having((c) => c.label, 'label', 'Turn shuffle on'),
        isA<MediaControl>().having((c) => c.label, 'label', 'Repeat all'),
      ]);
      expect(state.androidCompactActionIndices, [0, 1, 2]);
      await audio.customAction('repeat');
      expect(audio.playbackState.value.controls.last.label, 'Repeat one');
      await audio.customAction('shuffle');
      expect(audio.playQueue.value.shuffled, isTrue);
      await audio.pause();
      await settle();
      expect(audio.playbackState.value.controls[1], MediaControl.play);
    });

    test('there is no next after the last song, only repeat', () async {
      await start('AB', at: 1);
      List<Object?> labels() => [
        for (final c in audio.playbackState.value.controls) c.label,
      ];
      expect(labels(), [
        MediaControl.skipToPrevious.label,
        MediaControl.pause.label,
        'Repeat all',
        'Turn shuffle on',
      ]);
      expect(audio.playbackState.value.androidCompactActionIndices, [0, 1]);
      await audio.customAction('repeat');
      expect(audio.playbackState.value.controls[2], MediaControl.skipToNext);
    });

    test('back plays the last song again once the list is over', () async {
      await start('AB', at: 1);
      player.position = const Duration(seconds: 200);
      player.emit(ProcessingState.completed);
      await settle();
      expect(audio.playbackState.value.playing, isFalse);
      await audio.skipToPrevious();
      await settle();
      expect((title(), player.playing), ('B', true));
      expect(player.position, Duration.zero);
      // Once it plays, it works as always.
      await audio.skipToPrevious();
      await settle();
      expect(title(), 'A');
    });

    test('the song shows at once, its cover when it is there', () async {
      await start('AB');
      expect(audio.mediaItem.value?.artUri, isNull);
      final cover = Uri.file('/covers/a.jpg');
      shelf.covers['A']!.complete(cover);
      await settle();
      expect(audio.mediaItem.value?.artUri, cover);
    });

    test('a cover that comes too late is ignored', () async {
      await start('AB');
      final late = shelf.covers['A']!;
      player.runOn();
      await settle();
      late.complete(Uri.file('/covers/a.jpg'));
      await settle();
      expect((title(), audio.mediaItem.value?.artUri), ('B', null));
    });

    test('a cover that fails is only a missing cover', () async {
      await start('A');
      shelf.covers['A']!.completeError(StateError('gone'));
      await settle();
      expect((title(), audio.error.value), ('A', null));
    });
  });

  group('on a slow connection', () {
    test('next stops the download of the song it leaves', () async {
      shelf.onDisk = false;
      await start('ABC');
      await audio.skipToNext();
      await settle();
      expect(shelf.last('A').closed, isTrue);
      expect(shelf.last('B').closed, isFalse);
    });

    test('a tap does not wait for the next song to open', () async {
      shelf.stuck.add('B');
      await start('AB');
      await start('C');
      expect((title(), player.playing), ('C', true));
    });

    test('a stall that is over is not blamed later', () async {
      shelf.onDisk = false;
      await start('AB');
      shelf.last('A').failure = const Stalled();
      await fetchCurrent();
      shelf.last('A').stalled = false;
      player.emit(ProcessingState.buffering);
      await settle();
      expect((audio.error.value, player.playing), (null, true));
      player.fail(at: 0);
      await until(() => title() == 'B');
      expect(audio.error.value, startsWith('Skipped "A"'));
    });
  });

  group('with the mixer', () {
    late List<ControlledPlayer> mixers;

    setUp(() {
      mixers = [];
      audio = Playback(
        createPlayer: create,
        createMixer: () {
          final made = create();
          mixers.add(made);
          return made;
        },
      )..mixes = true;
    });

    test('a skip to a song that still arrives is a load', () async {
      shelf.onDisk = false;
      await start('ABC');
      final a = shelf.last('A'), b = shelf.last('B');
      final load = Completer<Duration?>();
      player.loads.add(load);
      unawaited(audio.skipToNext());
      await settle();
      // What has arrived is kept, and A no longer takes the line.
      expect((title(), audio.loading.value), ('B', true));
      expect((a.closed, b.closed, shelf.last('B')), (true, false, b));
      b.failure = const Stalled();
      await audio.skipToNext();
      await settle();
      expect((title(), b.closed), ('C', true));
      load.complete(null);
      await settle();
      expect((title(), audio.loading.value), ('C', false));
    });

    test('a jump during a skip stays in the new song', () async {
      await start('AB');
      final slow = player.seeking = Completer<void>();
      unawaited(audio.skipToNext());
      await settle();
      await audio.seek(const Duration(seconds: 30));
      slow.complete();
      await settle();
      expect((title(), player.names.first), ('B', 'B'));
      expect(player.log.lastWhere((e) => e.startsWith('set')), endsWith('30'));
    });

    test('unplugged headphones also pause a skip', () async {
      await start('AB');
      await audio.pause();
      final slow = player.seeking = Completer<void>();
      unawaited(audio.skipToNext());
      await settle();
      audio.quiet();
      slow.complete();
      await settle();
      expect((title(), player.playing), ('B', false));
    });

    test('a load that is cancelled is not gone on with', () async {
      shelf.onDisk = false;
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('AB')));
      await settle();
      await audio.cancelLoading();
      await settle();
      expect((mixers.single.disposed, shelf.last('A').closed), (true, true));
      await audio.play();
      await settle();
      expect((title(), player.playing, mixers.length), ('A', true, 2));
    });

    test('another speed during a load takes the other player', () async {
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      await audio.setSpeed(1.5);
      await settle();
      expect((mixers.single.disposed, players.length), (true, 2));
      expect((title(), player.playing, player.speed), ('A', true, 1.5));
    });
  });

  group('locked screen', () {
    late List<PlaybackState> states;
    void record() {
      states = [];
      final sub = audio.playbackState.skip(1).listen(states.add);
      addTearDown(sub.cancel);
    }

    test('skipping a bad song keeps the controls and the sound on', () async {
      await start('ABC');
      record();
      player.fail(at: 0);
      await settle();
      expect(title(), 'B');
      expect(
        states.map((s) => s.processingState),
        isNot(contains(AudioProcessingState.idle)),
      );
      expect(states.map((s) => s.playing), everyElement(isTrue));
    });

    test(
      'a lost connection can be paused, which leaves a play button',
      () async {
        shelf.onDisk = false;
        await start('A');
        shelf.last('A').failure = const Stalled();
        await fetchCurrent();
        record();
        player.fail(at: 0);
        await settle();
        expect(
          states.map((s) => s.processingState),
          isNot(contains(AudioProcessingState.idle)),
        );
        expect(states.last.controls[1], MediaControl.pause);
        await audio.pause();
        await settle();
        expect(states.last.playing, isFalse);
        expect(states.last.processingState, AudioProcessingState.ready);
        expect(states.last.controls[1], MediaControl.play);
      },
    );

    test('quick taps keep the controls', () async {
      await start('A');
      record();
      player.loads.addAll([Completer(), Completer()]);
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      unawaited(audio.playAll(shelf.songs('C')));
      await settle();
      player.emit(ProcessingState.idle);
      await settle();
      expect(
        states.map((s) => s.processingState),
        isNot(contains(AudioProcessingState.idle)),
      );
    });

    test('a song that starts never looks paused', () async {
      record();
      await start('A');
      expect(states.map((s) => s.playing), everyElement(isTrue));
      expect(states.last.processingState, AudioProcessingState.ready);
    });

    test('a song that loads paused is ready to play', () async {
      await audio.playAll(shelf.songs('A'));
      player.loads.add(Completer()..complete());
      unawaited(audio.playAll(shelf.songs('B')));
      await audio.pause();
      await settle();
      final state = audio.playbackState.value;
      expect(state.processingState, AudioProcessingState.ready);
      expect(state.playing, isFalse);
    });

    test('stop takes the controls away', () async {
      await start('A');
      await audio.stop();
      expect(
        audio.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });

    test('a pause by the phone stays a pause', () async {
      final servers = <RangeServer>[];
      audio = Playback(
        createPlayer: create,
        openServer: () async {
          servers.add(await RangeServer.open());
          return servers.last;
        },
      );
      shelf.onDisk = false;
      await start('AB');
      player.playing = false;
      await settle();
      await servers.single.close();
      player.fail(at: 0);
      await until(() => servers.length == 2 && !audio.loading.value);
      await settle();
      expect((title(), player.playing), ('A', false));
      await audio.play();
      await settle();
      expect(player.playing, isTrue);
    });
  });

  group('cancel', () {
    test('stops the load and stays on the song', () async {
      shelf.onDisk = false;
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('AB')));
      await settle();
      await audio.cancelLoading();
      expect(audio.loading.value, isFalse);
      expect(audio.cancelled.value, isTrue);
      expect(audio.error.value, isNull);
      expect(title(), 'A');
      expect(audio.playbackState.value.playing, isFalse);
      expect(shelf.last('A').closed, isTrue);
      await audio.play();
      await settle();
      expect(audio.cancelled.value, isFalse);
      expect((title(), player.playing), ('A', true));
      expect(shelf.last('A').closed, isFalse);
    });

    test('a load that fails after it says nothing', () async {
      shelf.onDisk = false;
      final load = Completer<Duration?>();
      player.loads.add(load);
      unawaited(audio.playAll(shelf.songs('AB')));
      await settle();
      await audio.cancelLoading();
      load.completeError(PlayerException(1, 'closed', 0));
      await settle();
      expect((title(), audio.error.value), ('A', null));
      expect(audio.cancelled.value, isTrue);
      await audio.play();
      await settle();
      expect((title(), player.playing), ('A', true));
    });

    test('play right after it still gets the song', () async {
      shelf.onDisk = false;
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      final cancel = audio.cancelLoading();
      await Future.wait([cancel, audio.play()]);
      await settle();
      expect(player.playing, isTrue);
      expect(shelf.last('A').closed, isFalse);
      expect(audio.cancelled.value, isFalse);
    });

    test('a song that is there already is left alone', () async {
      await start('A');
      await audio.cancelLoading();
      expect(audio.cancelled.value, isFalse);
      expect(player.playing, isTrue);
    });

    test('the lock screen gets its play button back', () async {
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      expect(player.processingState, ProcessingState.loading);
      await audio.cancelLoading();
      await settle();
      final state = audio.playbackState.value;
      expect(state.processingState, AudioProcessingState.ready);
      expect(state.controls[1], MediaControl.play);
    });

    test('the song before can fail late without harm', () async {
      shelf
        ..onDisk = false
        ..stuck.addAll('BC'.split(''));
      await start('ABC');
      unawaited(audio.jumpTo(id('B')));
      await settle();
      unawaited(audio.cancelLoading());
      unawaited(audio.jumpTo(id('C')));
      await settle();
      shelf.last('A').failure = const Stalled();
      await fetchCurrent().catchError((_) {});
      await settle();
      expect((title(), audio.loading.value), ('C', true));
      expect(audio.error.value, isNull);
    });

    test('a song of another list can fail late too', () async {
      shelf.onDisk = false;
      await start('A');
      shelf.stuck.add('B');
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      shelf.last('A').failure = const Stalled();
      await fetchCurrent().catchError((_) {});
      await settle();
      expect((title(), audio.loading.value), ('B', true));
      expect(audio.error.value, isNull);
    });

    test('pause and play while it loads reach the lock screen', () async {
      shelf.stuck.add('A');
      unawaited(audio.playAll(shelf.songs('A')));
      await settle();
      bool playing() => audio.playbackState.value.playing;
      expect(playing(), isTrue);
      await audio.pause();
      await settle();
      expect(playing(), isFalse);
      unawaited(audio.play());
      await settle();
      expect(playing(), isTrue);
    });

    test('a speed chosen while it loads is there when it plays', () async {
      final slow = Completer<Duration?>();
      await start('A');
      player.loads.add(slow);
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      await audio.setSpeed(1.5);
      slow.complete(null);
      await settle();
      expect((title(), player.playing, player.speed), ('B', true, 1.5));
    });

    test('next goes on after it', () async {
      player.loads.add(Completer());
      unawaited(audio.playAll(shelf.songs('AB')));
      await settle();
      await audio.cancelLoading();
      await audio.skipToNext();
      await settle();
      expect((title(), player.playing), ('B', true));
      expect(audio.cancelled.value, isFalse);
    });
  });

  test('a song that loads says how far it is', () async {
    shelf.onDisk = false;
    final slow = Completer<Duration?>();
    player.loads.add(slow);
    unawaited(audio.playAll(shelf.songs('A')));
    await settle();
    shelf.last('A').loaded.value = .4;
    expect((audio.loading.value, audio.loaded.value), (true, .4));
    slow.complete(null);
    await settle();
    expect((audio.loading.value, audio.loaded.value), (false, .4));
  });

  test('ten seconds back and forward stay inside the song', () async {
    player.duration = const Duration(seconds: 60);
    await start('A');
    await audio.rewind();
    expect(player.position, Duration.zero);
    await audio.fastForward();
    await audio.fastForward();
    expect(player.position.inSeconds, 20);
    await audio.rewind();
    expect(player.position.inSeconds, 10);
    for (var i = 0; i < 9; i++) {
      await audio.fastForward();
    }
    expect(player.position.inSeconds, 59);
    expect(title(), 'A');
  });

  group('the length and the place in an MP3', () {
    ProgressiveAudioSource source() =>
        player.sources[player.index] as ProgressiveAudioSource;

    test('are exact for a finished file', () async {
      player.duration = const Duration(seconds: 180);
      await start('A');
      final options = source().options!;
      expect(options.androidExtractorOptions!.mp3Flags, 4);
      expect(options.darwinAssetOptions!.preferPreciseDurationAndTiming, true);
      expect(audio.mediaItem.value!.duration!.inSeconds, 180);
    });

    test('come from Telegram while the song streams', () async {
      shelf.onDisk = false;
      player.duration = const Duration(seconds: 394);
      await start('A');
      expect(source().options, isNull);
      expect(audio.mediaItem.value!.duration!.inSeconds, 200);
      player.emit();
      expect(audio.mediaItem.value!.duration!.inSeconds, 200);
    });

    test('go on after a length that was guessed too short', () async {
      shelf.onDisk = false;
      player.duration = const Duration(seconds: 33);
      await start('A');
      final seen = <int>[];
      audio.positions.listen((at) => seen.add(at.inSeconds));
      player.position = player.duration!;
      player.beyond = const Duration(seconds: 33);
      player.tick();
      for (final at in [34, 35]) {
        player.beyond = Duration(seconds: at);
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      expect(seen.toSet(), containsAll([34, 35]));
      expect(audio.position.inSeconds, 35);

      await audio.pause();
      await settle();
      seen.clear();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(seen, isEmpty);
      expect(audio.position.inSeconds, 35);
    });

    test('are exact from the first skip after the download', () async {
      shelf.onDisk = false;
      await start('A');
      player.position = const Duration(seconds: 50);
      await audio.fastForward();
      expect(player.log.last, 'seek 60 0');

      shelf.onDisk = true;
      shelf.last('A').complete = true;
      final cover = Uri.file('/cover.jpg');
      audio.mediaItem.add(audio.mediaItem.value!.copyWith(artUri: cover));
      unawaited(audio.fastForward());
      unawaited(audio.fastForward());
      await settle();
      expect(source().uri, Uri.file('/music/A'));
      expect((player.position.inSeconds, player.playing), (80, true));
      expect(audio.mediaItem.value!.artUri, cover);

      final loads = player.count('set');
      await audio.rewind();
      expect(player.log.last, 'seek 70 0');
      expect(player.count('set'), loads);
    });

    test('do not bring the cover of another song', () async {
      shelf.onDisk = false;
      shelf.stuck.add('B');
      await start('AB');
      audio.mediaItem.add(
        audio.mediaItem.value!.copyWith(artUri: Uri.file('/a.jpg')),
      );
      unawaited(audio.skipToNext());
      await settle();
      expect(title(), 'B');
      audio.mediaItem.add(
        audio.mediaItem.value!.copyWith(artUri: Uri.file('/b.jpg')),
      );
      unawaited(audio.skipToPrevious());
      await settle();
      expect((title(), audio.mediaItem.value!.artUri), ('A', null));
    });

    test('need the whole file, not only its end', () async {
      shelf.onDisk = false;
      await start('A');
      shelf.last('A').loaded.value = 1;
      await audio.seek(const Duration(seconds: 30));
      expect(player.count('set'), 1);
      expect(player.log.last, 'seek 30 0');
    });

    test('are reported at once after the switch to the file', () async {
      shelf.onDisk = false;
      await start('A');
      shelf.onDisk = true;
      shelf.last('A').complete = true;
      await audio.seek(const Duration(seconds: 30));
      await settle();
      final state = audio.playbackState.value;
      expect(state.processingState, AudioProcessingState.ready);
      expect(state.playing, isTrue);
    });

    test('can be longer than Telegram says', () async {
      shelf.onDisk = false;
      player.duration = const Duration(seconds: 400);
      await start('A');
      player.position = const Duration(seconds: 210);
      player.tick();
      await settle();
      expect(audio.mediaItem.value!.duration!.inSeconds, 400);
      await audio.fastForward();
      expect(player.position.inSeconds, 220);
    });

    test('can be longer than anyone says', () async {
      shelf.onDisk = false;
      player.duration = const Duration(seconds: 100);
      await start('A');
      player.position = const Duration(seconds: 205);
      player.tick();
      await settle();
      final length = audio.mediaItem.value!.duration!;
      expect(length.inSeconds, greaterThan(205));
      player.emit();
      player.tick();
      await settle();
      expect(audio.mediaItem.value!.duration, length);
    });

    test('of the last song stay with it', () async {
      shelf.onDisk = false;
      await start('AB');
      player.duration = const Duration(seconds: 400);
      player.position = const Duration(seconds: 210);
      player.seeking = Completer<void>();
      unawaited(audio.skipToNext());
      await settle();
      player.tick();
      await settle();
      expect(title(), 'B');
      expect(audio.mediaItem.value!.duration!.inSeconds, 200);
    });

    test('of a sample can be changed', () async {
      final bytes = SampleBytes(Sample.surf, Uint8List(100));
      await audio.playAll([
        (song: Sample.surf.song, open: () => bytes, cover: null),
      ]);
      await settle();
      await audio.seek(const Duration(seconds: 30));
      expect(player.position.inSeconds, 30);
    });

    test('never go back with a step forward', () async {
      player.duration = const Duration(seconds: 100);
      await start('A');
      player.position = const Duration(seconds: 105);
      await audio.fastForward();
      expect(player.position.inSeconds, 105);
    });

    test('are guessed on Android when nobody knows them', () async {
      final song = shelf.song('A');
      final item = (
        song: Song.fromJson(song.song.toJson()..['duration'] = 0),
        open: song.open,
        cover: song.cover,
      );
      await audio.playAll([item]);
      await settle();
      expect(source().options?.androidExtractorOptions, isNull);

      // The guess can be too short, then the clock goes on.
      player.duration = player.position = const Duration(seconds: 33);
      player.beyond = const Duration(seconds: 40);
      final seen = <Duration?>[];
      audio.mediaItem.listen((item) => seen.add(item?.duration));
      for (var i = 0; i < 4; i++) {
        player.tick();
        await settle();
      }
      expect(audio.position.inSeconds, 40);
      expect(seen.toSet().length, lessThanOrEqualTo(2));
      expect(seen.last!.inSeconds, greaterThan(40));
    });

    test('stay as they are when the file is gone again', () async {
      shelf.onDisk = false;
      await start('A');
      shelf.last('A').complete = true;
      await audio.seek(const Duration(seconds: 30));
      await audio.seek(const Duration(seconds: 40));
      expect(player.position.inSeconds, 40);
      expect(player.count('set'), 2);
    });
  });

  test('a pause holds while the song goes back to its start', () async {
    await start('A');
    await audio.pause();
    player.processingState = ProcessingState.completed;
    final back = player.seeking = Completer<void>();
    unawaited(audio.play());
    await settle();
    await audio.pause();
    back.complete();
    await settle();
    expect(player.playing, isFalse);
  });

  test('a chat can have its own speed', () async {
    audio.speedOf = (song) => song.title == 'B' ? 1.5 : null;
    await start('ABC');
    await audio.setSpeed(1.2);
    await audio.skipToNext();
    await settle();
    expect((title(), player.speed), ('B', 1.5));
    await audio.setSpeed(2);
    await audio.skipToNext();
    await settle();
    expect((title(), player.speed), ('C', 1.2));
  });

  test(
    'a song that still plays keeps its speed while the next loads',
    () async {
      audio.speedOf = (song) => song.title == 'B' ? 2 : null;
      shelf.stuck.add('B');
      await start('A');
      unawaited(audio.playAll(shelf.songs('B')));
      await settle();
      expect((title(), audio.speed.value), ('B', 2));
      expect((player.playing, player.speed), (true, 1));
      shelf.stuck.clear();
      await start('B');
      expect((player.playing, player.speed), (true, 2));
    },
  );
}
