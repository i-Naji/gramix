import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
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
