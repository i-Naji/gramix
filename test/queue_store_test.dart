import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/queue_keeper.dart';
import 'package:gramix/playback/queue_store.dart';

import 'fake_player.dart';

void main() {
  late Directory folder;
  late File file;
  late QueueStore store;
  late Shelf shelf;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gramix-queue-');
    file = File('${folder.path}/queue.json');
    store = QueueStore(file);
    shelf = Shelf();
  });
  tearDown(() => folder.delete(recursive: true));

  group('store', () {
    test('500 songs come back as they were', () async {
      final songs = [for (var i = 0; i < 500; i++) shelf.song('Song $i')];
      final queue = PlayQueue.of(songs, start: 321).withRepeat(Repeat.all);
      await store.save(queue, const Duration(seconds: 95));
      final back = (await QueueStore(file).load())!;
      expect(back.songs.length, 500);
      expect(back.songs[321].title, 'Song 321');
      expect((back.index, back.repeat), (321, Repeat.all));
      expect(back.position, const Duration(seconds: 95));
      expect(folder.listSync().length, 1);
    });

    test('knows which songs were added by hand', () async {
      final queue = PlayQueue.of(shelf.songs('ABC'), start: 1);
      await store.save(queue.addLast(shelf.song('X')), Duration.zero);
      expect((await store.load())?.added, {2});
      await store.save(queue, Duration.zero);
      expect((await store.load())?.added, isEmpty);
    });

    test('a damaged file is the same as none', () async {
      expect(await store.load(), isNull);
      await store.save(PlayQueue.of(shelf.songs('AB')), Duration.zero);
      final whole = await file.readAsString();
      for (final text in [
        '',
        whole.substring(0, whole.length ~/ 2),
        '[]',
        '{"version":1}',
        whole.replaceFirst('"index":0', '"index":7'),
      ]) {
        await file.writeAsString(text);
        expect(await store.load(), isNull, reason: text);
      }
    });

    test('the cover comes back while its file is there', () async {
      final cover = File('${folder.path}/cover.jpg')..writeAsBytesSync([1]);
      final queue = PlayQueue.of(shelf.songs('A'));
      await store.save(queue, Duration.zero, cover: cover.uri);
      expect((await store.load())?.cover, cover.uri);
      cover.deleteSync();
      expect((await store.load())?.cover, isNull);
    });

    test('knows the list the songs came from', () async {
      const lists = [
        SongList(
          Within(chat: -100, folder: 2, smart: Smart.popular, artist: 'Sea'),
          query: 'surf',
          order: SongOrder.views,
        ),
        SongList(Within(playlist: 3, liked: true, saved: true)),
        SongList(Within(atLeast: 60, atMost: 300, since: 1700000000)),
        SongList.channel(-1007),
        SongList.tag('🎧'),
        SongList.profile(5),
      ];
      final queue = PlayQueue.of(shelf.songs('AB'));
      for (final list in lists) {
        await store.save(
          queue,
          Duration.zero,
          from: (
            list: list,
            end: shelf.song('B').song,
            here: null,
            backwards: true,
          ),
        );
        final from = (await store.load())!.from!;
        expect(from.list.toJson(), list.toJson());
        expect((from.end?.title, from.here, from.backwards), ('B', null, true));
      }
      expect(lists.first.toJson(), {
        'chat': -100,
        'folder': 2,
        'artist': 'Sea',
        'smart': 'popular',
        'query': 'surf',
        'order': 'views',
      });
    });

    test('a mix can be undone after a restart', () async {
      final mixed = PlayQueue.of(
        shelf.songs('ABCDEFGH'),
        start: 2,
        shuffle: true,
      );
      await store.save(mixed, Duration.zero);
      final saved = (await store.load())!;
      final back = PlayQueue.of(
        saved.songs,
        start: saved.index,
        order: saved.order,
      );
      expect(back.shuffled, isTrue);
      final plain = back.withShuffle(false);
      expect(plain.entries.map((e) => e.item.title).join(), 'ABCDEFGH');
      expect(plain.current?.item.title, 'C');
      final odd = PlayQueue.of(saved.songs, order: const [0, 0, 9]);
      expect(odd.shuffled, isFalse);
    });

    test('a song put here by hand never counts as part of the list', () async {
      var queue = PlayQueue.of(shelf.songs('ABC')).addLast(shelf.song('X'));
      queue = queue.move(1, 3, added: false);
      expect((queue.entries[3].added, queue.entries[3].byHand), (false, true));
      await store.save(queue, Duration.zero);
      final saved = (await store.load())!;
      expect(saved.added, isEmpty);
      expect(saved.byHand, {3});
    });

    test('a list it does not know leaves the songs', () async {
      await store.save(
        PlayQueue.of(shelf.songs('AB')),
        Duration.zero,
        from: (
          list: const SongList(Within(smart: Smart.popular)),
          end: null,
          here: null,
          backwards: false,
        ),
      );
      final text = store.file.readAsStringSync();
      store.file.writeAsStringSync(text.replaceFirst('popular', 'later'));
      final saved = await store.load();
      expect((saved?.songs.length, saved?.from), (2, null));
    });

    test('clear removes it, also when it is not there', () async {
      await store.save(PlayQueue.of(shelf.songs('A')), Duration.zero);
      await store.clear();
      await store.clear();
      expect(await file.exists(), isFalse);
    });
  });

  group('keeper', () {
    late ControlledPlayer player;
    late Playback audio;
    late QueueKeeper keeper;

    setUp(() {
      player = ControlledPlayer();
      audio = Playback(createPlayer: () => player);
      keeper = QueueKeeper(
        audio,
        store,
        every: const Duration(milliseconds: 30),
        calm: const Duration(milliseconds: 5),
      );
    });

    Future<void> wait([int ms = 60]) =>
        Future<void>.delayed(Duration(milliseconds: ms));
    Future<void> save(String names, {int at = 0, int seconds = 0}) =>
        store.save(
          PlayQueue.of(shelf.songs(names), start: at),
          Duration(seconds: seconds),
        );
    Future<void> begin() => keeper.begin((song) => shelf.song(song.title));

    test('brings the queue back paused and opens nothing', () async {
      await save('ABC', at: 1, seconds: 42);
      shelf.opened.clear();
      await begin();
      await wait();
      expect(audio.mediaItem.value?.title, 'B');
      expect(audio.position, const Duration(seconds: 42));
      expect(audio.playbackState.value.playing, isFalse);
      expect(shelf.opened, isEmpty);
      expect(shelf.covers.keys, ['B']);
      expect(player.log, isEmpty);
      await audio.play();
      await wait();
      expect(player.log.first, 'set B at 42');
      expect(player.playing, isTrue);
      await keeper.end();
      await audio.stop();
    });

    test('brings back what was added by hand as such', () async {
      final queue = PlayQueue.of(shelf.songs('ABC'), start: 1);
      await store.save(queue.addLast(shelf.song('X')), Duration.zero);
      await begin();
      expect(audio.playQueue.value.waiting.single.item.song.title, 'X');
      await keeper.end();
    });

    test('saves while playing and on pause', () async {
      Future<void> savedAt(int seconds) async {
        for (var i = 0; i < 200; i++) {
          if ((await store.load())?.position.inSeconds == seconds) return;
          await wait(10);
        }
        fail('$seconds seconds were never saved.');
      }

      await begin();
      await audio.playAll(shelf.songs('AB'));
      player.position = const Duration(seconds: 10);
      await savedAt(10);
      player.position = const Duration(seconds: 20);
      await audio.pause();
      await savedAt(20);
      await keeper.end();
      await audio.stop();
    });

    test('stop forgets the queue, end does not', () async {
      await begin();
      await audio.playAll(shelf.songs('AB'));
      player.position = const Duration(seconds: 7);
      await keeper.end();
      await audio.stop();
      await wait();
      expect((await store.load())?.position.inSeconds, 7);
      await begin();
      await audio.stop();
      await wait();
      expect(await store.load(), isNull);
      await keeper.end();
    });

    test('goes on with its list after a restart', () async {
      const list = SongList(Within(chat: 7), order: SongOrder.views);
      final asked = <(String, String, bool, bool)>[];
      SongSource source(SongList list) =>
          (after, {required shuffled, required backwards}) async {
            asked.add((
              '${list.within.chat} ${list.order.name}',
              after.title,
              shuffled,
              backwards,
            ));
            return shelf.songs(after.title == 'C' ? '' : 'BC');
          };
      await keeper.begin((song) => shelf.song(song.title), source: source);
      await audio.playAll(
        shelf.songs('AB'),
        source: (after, {required shuffled, required backwards}) async =>
            throw const NoConnection('Not now.'),
        list: list,
      );
      await wait();
      await keeper.end();
      await audio.stop();

      audio = Playback(createPlayer: () => player = ControlledPlayer());
      keeper = QueueKeeper(audio, store);
      await keeper.begin((song) => shelf.song(song.title), source: source);
      await audio.play();
      await wait();
      expect(asked.first, ('7 views', 'B', false, false));
      expect(
        [for (final e in audio.playQueue.value.entries) e.item.song.title],
        ['A', 'B', 'C'],
      );
      await keeper.end();
      await audio.stop();
    });

    test(
      'a list that could not go on tries again once a song is there',
      () async {
        var online = false;
        SongSource source(SongList list) =>
            (after, {required shuffled, required backwards}) async => online
            ? shelf.songs(after.title == 'B' ? '' : 'B')
            : throw const NoConnection('Not now.');
        await store.save(
          PlayQueue.of(shelf.songs('A')),
          Duration.zero,
          from: (
            list: const SongList.channel(-1007),
            end: null,
            here: null,
            backwards: false,
          ),
        );
        await keeper.begin((song) => shelf.song(song.title), source: source);
        await wait();
        player.loads.add(Completer());
        final load = player.loads.single;
        final playing = audio.play();
        await wait();
        online = true;
        load.complete(const Duration(seconds: 100));
        await playing;
        await wait();
        expect(audio.playQueue.value.entries, hasLength(2));
        await keeper.end();
        await audio.stop();
      },
    );

    test('the place of the current song survives a restart', () async {
      final here = shelf.song('A').song;
      const place = {
        'order': 'views',
        'list': 'x',
        'at': [7],
      };
      Library.putBack(here, place);
      await store.save(
        PlayQueue.of(shelf.songs('AB')),
        Duration.zero,
        from: (
          list: const SongList(Within(), order: SongOrder.views),
          end: null,
          here: here,
          backwards: false,
        ),
      );
      await keeper.begin(
        (song) => shelf.song(song.title),
        source: (_) =>
            (after, {required shuffled, required backwards}) async => [],
      );
      expect(Library.placeOf(audio.origin!.here!), place);
      await keeper.end();
      await audio.stop();
    });

    test('a shuffled list stays shuffled', () async {
      final asked = <bool>[];
      SongSource source(SongList list) =>
          (after, {required shuffled, required backwards}) async {
            asked.add(shuffled);
            return shelf.songs('ABC');
          };
      final order = PlayQueue.of(shelf.songs('ABC'), shuffle: true);
      await store.save(
        order,
        Duration.zero,
        from: (
          list: const SongList(Within()),
          end: null,
          here: null,
          backwards: false,
        ),
      );
      await keeper.begin((song) => shelf.song(song.title), source: source);
      final queue = audio.playQueue.value;
      expect(queue.shuffled, isTrue);
      expect(
        [for (final e in queue.entries) e.item.song.title],
        [for (final e in order.entries) e.item.song.title],
      );
      await audio.play();
      await wait();
      expect(asked.first, isTrue);
      expect(audio.playQueue.value.entries, hasLength(3));
      await keeper.end();
      await audio.stop();
    });

    test('a mix does not repeat what it dropped before a restart', () async {
      final many = String.fromCharCodes([
        for (var i = 0; i < 300; i++) 0x4e00 + i,
      ]);
      SongSource source(SongList list) =>
          (after, {required shuffled, required backwards}) async =>
              shelf.songs('${many}Z');
      await begin();
      await audio.playAll(
        shelf.songs(many),
        shuffle: true,
        source: source(const SongList(Within())),
        list: const SongList(Within()),
      );
      await audio.jumpTo(audio.playQueue.value.entries[290].id);
      await wait();
      List<String> titles() => [
        for (final e in audio.playQueue.value.entries) e.item.song.title,
      ];
      expect(titles().length, lessThan(300));
      expect(titles().last, 'Z');
      await keeper.end();
      await audio.stop();

      audio = Playback(createPlayer: () => player = ControlledPlayer());
      keeper = QueueKeeper(audio, store);
      await keeper.begin((song) => shelf.song(song.title), source: source);
      final before = titles().length;
      await audio.play();
      await wait();
      expect(titles(), hasLength(before));
      await keeper.end();
      await audio.stop();
    });

    test('keeps the speed', () async {
      await begin();
      await audio.playAll(shelf.songs('AB'));
      await audio.setSpeed(1.5);
      await wait();
      await keeper.end();
      await audio.stop();
      audio = Playback(createPlayer: () => player = ControlledPlayer());
      keeper = QueueKeeper(audio, store);
      await begin();
      expect((audio.speed.value, audio.usualSpeed), (1.5, 1.5));
      await keeper.end();
      await audio.stop();
    });

    test('saves the usual speed also when this song keeps its own', () async {
      await begin();
      audio.speedOf = (_) => 1.5;
      await audio.playAll(shelf.songs('AB'));
      await wait();
      await audio.pause();
      await wait();
      audio.usualSpeed = 1.25;
      await wait();
      expect((await store.load())?.speed, 1.25);
      await keeper.end();
      await audio.stop();
    });

    test('a song tapped first wins over the saved queue', () async {
      await save('ABC');
      final begun = begin();
      await audio.playAll(shelf.songs('Z'));
      await begun;
      expect(audio.mediaItem.value?.title, 'Z');
      await keeper.end();
      await audio.stop();
    });
  });
}
