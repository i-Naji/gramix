import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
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
      expect(shelf.last('B').closed, isTrue);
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
}
