import 'dart:convert';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/song.dart';

import 'songs.dart';

class _Slow extends QueryInterceptor {
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (statement.contains('COUNT(')) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    return executor.runSelect(statement, args);
  }
}

void main() {
  late Library library;
  setUp(() {
    library = Library(LibraryDb(NativeDatabase.memory()));
    addTearDown(library.close);
  });

  Future<List<String>> keys({String query = '', int? chat}) async => [
    for (final s in await library.page(
      query: query,
      within: Within(chat: chat),
    ))
      s.key,
  ];

  test('paging gives every song once, also with equal dates', () async {
    await library.save([
      for (var i = 0; i < 250; i++) song(i, chat: i % 3, date: 5),
    ]);
    final seen = <String>[];
    Song? last;
    while (true) {
      final page = await library.page(after: last, limit: 100);
      if (page.isEmpty) break;
      seen.addAll(page.map((s) => s.key));
      last = page.last;
    }
    expect(seen, hasLength(250));
    expect(seen.toSet(), hasLength(250));
  });

  test('newest first, with everything the row needs', () async {
    await library.save([song(1, date: 10), song(2, date: 30, artist: 'Sea')]);
    final [first, second] = await library.page();
    expect((first.key, first.artist, first.date), ('1:2', 'Sea', 30));
    expect(second.key, '1:1');
  });

  test('of several copies only the newest is listed', () async {
    await library.save([song(1, unique: 'same', date: 10)]);
    await library.save([song(9, chat: 2, unique: 'same', date: 20)]);
    await library.save([song(5, chat: 3, unique: 'same', date: 15)]);
    expect(await keys(), ['2:9']);
    expect(await library.count().first, 1);
    expect(await keys(chat: 1), ['1:1']);
    await library.remove(2, [9]);
    expect(await keys(), ['3:5']);
  });

  test('songs without a file id are never treated as copies', () async {
    await library.save([song(1, unique: ''), song(2, unique: '')]);
    expect(await keys(), hasLength(2));
  });

  test('an edited post updates its song and frees the old copy', () async {
    await library.save([song(1, unique: 'a'), song(2, unique: 'a')]);
    await library.save([song(2, unique: 'b', title: 'New')]);
    expect(await keys(), ['1:2', '1:1']);
    expect((await library.page()).first.title, 'New');
  });

  test('search folds spelling, takes words in any order', () async {
    await library.save([
      song(1, title: 'کتاب شب', artist: 'علی'),
      song(2, title: '100% Love', artist: 'Sea'),
      song(3, title: '100 Days'),
    ]);
    expect(await keys(query: 'كتاب'), ['1:1']);
    expect(await keys(query: 'علي كتاب'), ['1:1']);
    expect(await keys(query: '100%'), ['1:2']);
    expect(await keys(query: '_'), isEmpty);
    expect(await library.count(query: '100').first, 2);
  });

  test('the place is saved together with the page', () async {
    expect(await library.point(), Library.start);
    const point = (next: 'abc', since: 3, started: 9, synced: 1);
    await library.save(
      [song(1)],
      chats: const [Chat(1, 'Music')],
      point: point,
    );
    expect(await library.point(), point);
    expect(await library.chatIds(), {1});
    await library.db.customStatement(
      "CREATE TRIGGER full BEFORE INSERT ON songs BEGIN SELECT RAISE(ABORT, 'full'); END",
    );
    const later = (next: 'def', since: 3, started: 9, synced: 1);
    await expectLater(library.save([song(2)], point: later), throwsA(anything));
    expect(await library.point(), point);
  });

  test('clear leaves nothing', () async {
    await library.save(
      [song(1)],
      chats: const [Chat(1, 'Music')],
      point: (next: 'x', since: 1, started: 1, synced: 1),
    );
    await library.clear();
    expect(await keys(), isEmpty);
    expect(await library.chatIds(), isEmpty);
    expect(await library.point(), Library.start);
  });

  test('count follows changes', () async {
    final counts = <int>[];
    final sub = library.count().listen(counts.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await library.save([song(1), song(2)]);
    await pumpEventQueue();
    await library.remove(1, [1]);
    await pumpEventQueue();
    expect(counts, [0, 2, 1]);
  });

  test('a song deleted while its page was loading stays away', () async {
    await library.remove(1, [2]);
    await library.save([song(1), song(2)]);
    expect(await keys(), ['1:1']);
    await library.save([song(2)], back: true);
    expect(await keys(), ['1:2', '1:1']);
  });

  test('chats come with their songs, the newest first', () async {
    await library.save(
      [
        song(1, date: 100),
        song(2, date: 300, title: 'Newest'),
        song(3, chat: 2, date: 200),
      ],
      chats: const [
        Chat(1, 'Tapes', kind: ChatKind.channel),
        Chat(2, 'Friends', kind: ChatKind.group),
        Chat(3, 'No songs'),
      ],
    );
    final chats = await library.chats(since: 150).first;
    expect(chats.map((c) => c.chat.title), ['Tapes', 'Friends']);
    expect((chats.first.songs, chats.first.fresh), (2, 1));
    expect(chats.first.length, const Duration(seconds: 2));
    expect(chats.first.latest.title, 'Newest');
    expect(chats.first.chat.kind, ChatKind.channel);
  });

  test('liked songs stay liked when another copy is posted', () async {
    await library.save([song(1, unique: 'a'), song(2)]);
    await library.like(song(1, unique: 'a'), true);
    await library.save([song(9, unique: 'a')]);
    final liked = await library.page(within: const Within(liked: true));
    expect(liked.map((s) => s.messageId), [9]);
    expect(await library.likes().first, {'a'});
    expect(
      (await library.totals(within: const Within(liked: true)).first).songs,
      1,
    );
    await library.like(song(9, unique: 'a'), false);
    expect(await library.page(within: const Within(liked: true)), isEmpty);
  });

  test('a shuffled page has every song once', () async {
    await library.save([for (var i = 0; i < 50; i++) song(i)]);
    final mixed = await library.page(shuffled: true, limit: 50);
    expect(mixed.map((s) => s.messageId).toSet(), hasLength(50));
    expect(
      mixed.map((s) => s.messageId),
      isNot([for (var i = 49; i >= 0; i--) i]),
    );
  });

  test('a song from the profile of a friend stays out of your chat', () async {
    const friend = Chat(77, 'Sara', kind: ChatKind.person);
    await library.save([], chats: const [friend]);
    await library.played(song(0, chat: 77));
    expect(await library.chats().first, isEmpty);
    await library.played(song(3, chat: 77));
    expect((await library.chats().first).single.chat.id, 77);
  });

  test('played songs come back, the last one first', () async {
    await library.save([
      song(1, unique: 'a'),
      song(2, unique: 'b'),
      song(3, unique: 'c'),
    ]);
    await library.played(song(1, unique: 'a'), at: 10);
    await library.played(song(2, unique: 'b'), at: 20);
    await library.played(song(1, unique: 'a'), at: 30);
    final recent = await library.recent(5).first;
    expect(recent.map((s) => s.messageId), [1, 2]);
  });

  test('playlists hold songs by file and forget them', () async {
    await library.save([song(1, unique: 'a'), song(2, unique: 'b')]);
    final id = await library.addPlaylist('Focus');
    await library.addTo(id, song(1, unique: 'a'));
    await library.addTo(id, song(1, unique: 'a'));
    final list = (await library.playlists().first).single;
    expect(
      (list.name, list.songs, list.covers.single.messageId),
      ('Focus', 1, 1),
    );
    final inside = await library.page(within: Within(playlist: id));
    expect(inside.map((s) => s.messageId), [1]);
    await library.removeFrom(id, song(1, unique: 'a'));
    expect(await library.page(within: Within(playlist: id)), isEmpty);
    await library.renamePlaylist(id, 'Deep focus');
    expect((await library.playlists().first).single.name, 'Deep focus');
    await library.deletePlaylist(id);
    expect(await library.playlists().first, isEmpty);
  });

  test('a long look at all songs ends while others are added', () async {
    final slow = Library(
      LibraryDb(NativeDatabase.memory().interceptWith(_Slow())),
    );
    addTearDown(slow.close);
    await slow.save([song(0)], chats: const [Chat(1, 'Tapes')]);
    final chats = <int>[], counts = <int>[], artists = <int>[];
    final all = [
      slow.chats().listen((now) => chats.add(now.single.songs)),
      slow.count().listen(counts.add),
      slow.artists().listen((now) => artists.add(now.length)),
    ];
    for (var i = 1; i < 30; i++) {
      await slow.save([song(i, artist: 'Raha')]);
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    expect(chats, isNotEmpty);
    expect(counts, isNotEmpty);
    expect(artists, isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(chats.last, 30);
    expect(counts.last, 30);
    for (final each in all) {
      await each.cancel();
    }
  });

  test('artists are counted once per song', () async {
    await library.save([
      song(1, unique: 'a', artist: 'Raha', date: 1),
      song(2, unique: 'a', artist: 'Raha', date: 2),
      song(3, unique: 'b', artist: 'Raha', date: 3),
      song(4, unique: 'c', artist: 'Ava'),
      song(5, unique: 'd', artist: ''),
    ]);
    final artists = await library.artists().first;
    expect(
      [for (final a in artists) (a.name, a.songs)],
      [('Ava', 1), ('Raha', 2)],
    );
    expect((await library.newestOf('Raha'))?.messageId, 3);
    expect(await library.newestOf('Nobody'), isNull);
    final his = await library.page(within: const Within(artist: 'Raha'));
    expect(his.map((s) => s.messageId), [3, 2]);
  });

  test('an artist is one, however the name is written', () async {
    await library.save([
      song(1, artist: 'EMINEM', date: 1),
      song(2, artist: 'Eminem', date: 2),
      song(3, artist: 'Eminem', date: 3),
      song(4, artist: ' eminem ', date: 4),
      song(5, artist: 'Eminem[@some_channel]', date: 5),
      song(6, artist: 'Eminem & Dido', date: 6),
      song(7, artist: 'علي', date: 7),
      song(8, artist: 'علی', date: 8),
      song(9, artist: 'علی', date: 9),
      song(10, artist: '\u200f', date: 10),
    ]);
    final artists = await library.artists().first;
    expect(
      [for (final a in artists) (a.name, a.songs)],
      [('Eminem', 5), ('Eminem & Dido', 1), ('علی', 3)],
    );
    for (final name in ['Eminem', 'eminem', 'EMINEM | @other_one']) {
      final his = await library.page(within: Within(artist: name));
      expect(his.map((s) => s.messageId), [5, 4, 3, 2, 1], reason: name);
    }
    expect((await library.newestOf('Eminem'))?.messageId, 5);
  });

  test('an artist is found by each way to write the name', () async {
    await library.save([
      song(1, artist: 'SamiLone'),
      song(2, artist: 'SamiLone'),
      song(3, artist: 'Sami Lone'),
      song(4, artist: '<unknown>'),
    ]);
    final found = (await library.artists().first).single;
    expect((found.name, found.songs), ('SamiLone', 3));
    expect(found.words.split('\n'), ['samilone', 'sami lone']);
  });

  test('an artist is found without the signs in the name', () async {
    await library.save([song(1, artist: 'AC/DC')]);
    final found = (await library.artists().first).single;
    expect(found.words.split('\n'), ['ac/dc', 'acdc']);
  });

  test('a song knows every chat it was posted in', () async {
    await library.save(
      [
        song(1, unique: 'a', date: 10),
        song(2, chat: 2, unique: 'a', date: 30),
        song(3, chat: 2, unique: 'a', date: 20),
        song(4, chat: 2, unique: 'b'),
      ],
      chats: const [Chat(1, 'Tapes'), Chat(2, 'Friends')],
    );
    final copies = await library.copies('a');
    expect(
      [for (final c in copies) (c.chat.title, c.song.messageId)],
      [('Friends', 2), ('Tapes', 1)],
    );
    expect(await library.chatCounts({'a', 'b', ''}), {'a': 2});
  });

  test('the oldest songs can come first', () async {
    await library.save([for (var i = 0; i < 5; i++) song(i, date: i)]);
    final first = await library.page(order: SongOrder.oldest, limit: 2);
    expect(first.map((s) => s.messageId), [0, 1]);
    final next = await library.page(
      order: SongOrder.oldest,
      after: first.last,
      limit: 2,
    );
    expect(next.map((s) => s.messageId), [2, 3]);
  });

  group('sorted', () {
    Fame fame(int views, int reactions) =>
        (views: views, reactions: reactions, emoji: '❤');
    setUp(
      () => library.save([
        song(1, title: 'Pine', artist: 'Ava', duration: 90, fame: fame(5, 9)),
        song(2, title: 'afterglow', artist: 'Raha', duration: 300),
        song(3, title: 'Bloom', artist: 'raha', fame: fame(70, 2)),
        song(4, title: 'Gravity', artist: '', duration: 200, fame: fame(5, 1)),
        song(5, title: 'Surf', artist: 'Ava', duration: 10, fame: fame(5, 1)),
      ]),
    );

    Future<List<int>> ids(
      SongOrder order, {
      Within within = const Within(),
      bool backwards = false,
    }) async {
      final all = <Song>[];
      while (true) {
        final page = await library.page(
          within: within,
          order: order,
          backwards: backwards,
          after: all.lastOrNull,
          limit: 2,
        );
        if (page.isEmpty) break;
        all.addAll(page);
        expect(all.length, lessThan(9), reason: 'songs come twice');
      }
      return [for (final song in all) song.messageId];
    }

    test('by numbers and names, page by page', () async {
      expect(await ids(SongOrder.newest), [5, 4, 3, 2, 1]);
      expect(await ids(SongOrder.oldest), [1, 2, 3, 4, 5]);
      expect(await ids(SongOrder.views), [3, 5, 4, 1, 2]);
      expect(await ids(SongOrder.reactions), [1, 3, 5, 4, 2]);
      expect(await ids(SongOrder.title), [2, 3, 4, 1, 5]);
      expect(await ids(SongOrder.artist), [1, 5, 2, 3, 4]);
      expect(await ids(SongOrder.length), [2, 4, 1, 5, 3]);
    });

    test('one artist stays together, however the name is written', () async {
      await library.save([
        song(6, title: 'A', artist: 'AVA [@some_channel]'),
        song(7, title: 'B', artist: 'Ava Max'),
      ]);
      expect(await ids(SongOrder.artist), [6, 1, 5, 7, 2, 3, 4]);
    });

    test('backwards is the same list turned around', () async {
      for (final order in SongOrder.values) {
        expect(
          await ids(order, backwards: true),
          (await ids(order)).reversed,
          reason: order.name,
        );
      }
    });

    test('by how often you listened', () async {
      for (final message in [2, 2, 4]) {
        await library.listened(song(message));
      }
      expect(await ids(SongOrder.plays), [2, 4, 5, 3, 1]);
      expect(
        await ids(
          SongOrder.plays,
          within: const Within(smart: Smart.mostPlayed),
        ),
        [2, 4],
      );
    });

    test('liked songs start with the last one you liked', () async {
      await library.like(song(4), true, at: 10);
      await library.like(song(1), true, at: 20);
      expect(await ids(SongOrder.mine, within: const Within(liked: true)), [
        1,
        4,
      ]);
    });
  });

  test('forgotten songs are favourites you have not played for long', () async {
    const day = 86400;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await library.save([for (var i = 1; i < 6; i++) song(i)]);
    await library.like(song(1), true, at: now - 90 * day);
    await library.like(song(2), true, at: now - 90 * day);
    await library.played(song(2), at: now - day);
    await library.like(song(3), true);
    for (var i = 0; i < 3; i++) {
      await library.listened(song(4), at: now - (80 - i) * day);
    }
    await library.played(song(4), at: now - 78 * day);
    await library.listened(song(5), at: now - 90 * day);
    final found = await library.page(
      within: const Within(smart: Smart.forgotten),
    );
    expect({for (final song in found) song.messageId}, {1, 4});
  });

  test('popular songs were posted this month and seen by many', () async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    Fame seen(int views) => (views: views, reactions: 0, emoji: '');
    await library.save([
      song(1, date: now - 90 * 86400, fame: seen(900)),
      song(2, date: now - 9000, fame: seen(10)),
      song(3, date: now - 9001, fame: seen(20)),
      song(4, date: now),
    ]);
    const popular = Within(smart: Smart.popular);
    final found = await library.page(within: popular, order: popular.order);
    expect([for (final song in found) song.messageId], [3, 2]);
  });

  test('a playlist keeps the order you give it', () async {
    await library.save([for (var i = 1; i < 6; i++) song(i)]);
    final id = await library.addPlaylist('Focus');
    for (final message in [3, 1, 5, 2, 4]) {
      await library.addTo(id, song(message));
    }
    Future<List<int>> order() async => [
      for (final song in await library.page(
        within: Within(playlist: id),
        order: SongOrder.mine,
      ))
        song.messageId,
    ];
    expect(await order(), [3, 1, 5, 2, 4]);
    await library.addTo(id, song(3));
    expect(await order(), [3, 1, 5, 2, 4]);
    await library.arrange(id, [
      for (final i in [5, 4, 3, 2, 1]) 'u1-$i',
    ]);
    expect(await order(), [5, 4, 3, 2, 1]);
    final list = (await library.playlists().first).single;
    expect(list.songs, 5);
    expect([for (final song in list.covers) song.messageId], [5, 4, 3, 2]);
  });

  test('a folder has the songs of its chats, each once', () async {
    await library.save(
      [
        song(1, unique: 'a', date: 1),
        song(2, chat: 2, unique: 'a', date: 2),
        song(3, chat: 3, unique: 'a', date: 3),
        song(4, chat: 3, unique: 'b'),
        song(5, unique: 'c', date: 5),
      ],
      chats: const [Chat(1, 'One'), Chat(2, 'Two'), Chat(3, 'Three')],
    );
    await library.saveFolders([
      (id: 7, name: 'Music', chats: [2, 1, 1, 99]),
      (id: 6, name: 'Work', chats: [98]),
      (id: 5, name: 'Later', chats: [3]),
    ]);
    final folders = await library.folders().first;
    expect([for (final f in folders) f.name], ['Music', 'Later']);
    expect(folders.first.chats, {1, 2});
    final inside = await library.page(within: const Within(folder: 7));
    expect([for (final song in inside) song.messageId], [5, 2]);
    await library.saveFolders([]);
    expect(await library.folders().first, isEmpty);
  });

  Future<List<int>> all(
    SongOrder order, {
    Within within = const Within(),
  }) async {
    final seen = <int>[];
    Song? last;
    while (true) {
      final page = await library.page(
        within: within,
        order: order,
        after: last,
        limit: 7,
      );
      if (page.isEmpty) return seen;
      seen.addAll([for (final song in page) song.messageId]);
      last = page.last;
    }
  }

  test('every order gives every song once', () async {
    final songs = [
      for (var i = 1; i <= 40; i++)
        song(
          i,
          date: i ~/ 4,
          title: "It's ${i % 5}",
          artist: const ['', "O'Neil", "o'neil", 'Raha'][i % 4],
          duration: i % 3,
          fame: (views: i % 6, reactions: i % 2, emoji: ''),
        ),
    ];
    await library.save(songs);
    for (final song in songs.take(9)) {
      await library.listened(song);
    }
    for (final order in SongOrder.values) {
      final seen = await all(order);
      expect(seen, hasLength(40), reason: order.name);
      expect(seen.toSet(), hasLength(40), reason: order.name);
    }
  });

  Song seenBy(int message, int views) =>
      song(message, fame: (views: views, reactions: 0, emoji: ''));

  test('a list goes on where it was when its last song changes', () async {
    Future<List<Song>> next(Song after) =>
        library.page(order: SongOrder.views, after: after);
    await library.save([
      seenBy(1, 100),
      seenBy(2, 90),
      seenBy(3, 80),
      seenBy(4, 70),
    ]);
    final first = await library.page(order: SongOrder.views, limit: 2);
    expect([for (final song in first) song.messageId], [1, 2]);
    await library.save([seenBy(2, 75)]);
    expect((await next(first.last)).first.messageId, 3);
    await library.remove(1, [2]);
    expect([for (final s in await next(first.last)) s.messageId], [3, 4]);
  });

  test('a place in a list can be saved', () async {
    await library.save([for (var i = 1; i <= 6; i++) song(i)]);
    for (var i = 1; i <= 6; i++) {
      await library.like(song(i), true, at: i);
    }
    const liked = Within(liked: true);
    final page = await library.page(
      within: liked,
      order: SongOrder.mine,
      limit: 3,
    );
    final last = page.last;
    final saved = jsonDecode(jsonEncode(Library.placeOf(last)));
    final back = Song.fromJson(
      jsonDecode(jsonEncode(last.toJson())) as Map<String, dynamic>,
    );
    Library.putBack(back, saved);
    await library.like(last, false);
    final rest = await library.page(
      within: liked,
      order: SongOrder.mine,
      after: back,
    );
    expect([for (final s in rest) s.title], ['Song 3', 'Song 2', 'Song 1']);
    Library.putBack(back, {'order': 'later'});
    Library.putBack(back, null);
  });

  test('a song that leaves your likes does not end the list', () async {
    await library.save([for (var i = 1; i < 5; i++) song(i)]);
    for (var i = 1; i < 5; i++) {
      await library.like(song(i), true, at: i);
    }
    const liked = Within(liked: true);
    final first = await library.page(
      within: liked,
      order: SongOrder.mine,
      limit: 2,
    );
    await library.like(first.last, false);
    final next = await library.page(
      within: liked,
      order: SongOrder.mine,
      after: first.last,
    );
    expect([for (final song in next) song.messageId], [2, 1]);
  });

  test('titles are sorted before artists', () async {
    await library.save([
      song(1, title: 'Blue Moon', artist: 'Kev'),
      song(2, title: 'Blue', artist: 'Zed'),
    ]);
    expect(await all(SongOrder.title), [2, 1]);
    expect(await library.page(query: 'moon kev'), hasLength(1));
  });

  test('a place in one of your lists means nothing in another', () async {
    await library.save([for (var i = 1; i < 4; i++) song(i)]);
    await library.like(song(2), true, at: 900);
    final id = await library.addPlaylist('Focus');
    for (final i in [1, 2, 3]) {
      await library.addTo(id, song(i));
    }
    final [liked] = await library.page(
      within: const Within(liked: true),
      order: SongOrder.mine,
    );
    final next = await library.page(
      within: Within(playlist: id),
      order: SongOrder.mine,
      after: liked,
    );
    expect([for (final song in next) song.messageId], [3]);
  });

  group('a song from a chat that is not yours', () {
    const far = Chat(-1000000000009, 'Far Radio', kind: ChatKind.channel);
    final found = song(4, chat: far.id, title: 'Pine', unique: 'p');
    Future<List<String>> liked() async => [
      for (final s in await library.page(within: const Within(liked: true)))
        s.title,
    ];

    test('is kept when you like it, but its chat is not', () async {
      library.meet(far);
      await library.like(found, true);
      expect(await liked(), ['Pine']);
      expect((await library.copies('p')).single.chat.title, 'Far Radio');
      expect(await library.chats().first, isEmpty);
      expect(await library.unfinished(), isEmpty);
      expect(await library.chatIds(), isEmpty);
    });

    test('goes again when you no longer want it', () async {
      library.meet(far);
      final list = await library.addPlaylist('Trip');
      await library.like(found, true);
      await library.addTo(list, found);
      await library.like(found, false);
      expect(await keys(), [found.key]);
      await library.removeFrom(list, found);
      expect(await keys(), isEmpty);
      await library.addTo(list, found);
      await library.deletePlaylist(list);
      expect(await keys(), isEmpty);
    });

    test('of your own chats stays when you no longer like it', () async {
      await library.save([song(1)], chats: const [Chat(1, 'Mine')]);
      await library.like(song(1), true);
      await library.like(song(1), false);
      expect(await keys(), ['1:1']);
    });

    test('gets the name of its chat later, if it was not known', () async {
      await library.like(found, true);
      expect(await library.withoutDetails(), [far.id]);
      await library.describe(far);
      expect((await library.copies('p')).single.chat.title, 'Far Radio');
      expect(await library.withoutDetails(), isEmpty);
      expect(await library.chats().first, isEmpty);
    });

    test('is one of many once you join', () async {
      library.meet(far);
      await library.like(found, true);
      await library.save([song(8, chat: far.id)], chats: const [far]);
      expect((await library.chats().first).single.songs, 2);
      expect(await library.unfinished(), [(id: far.id, from: 0)]);
      await library.like(found, false);
      expect(await keys(), hasLength(2));
    });

    test('can come from a profile, where it has no post', () async {
      Song from(String file) =>
          song(0, chat: 5, unique: file, title: file, date: 1);
      library.meet(const Chat(5, 'Sara', kind: ChatKind.person));
      await library.like(from('a'), true, at: 1);
      await library.like(from('b'), true, at: 2);
      await library.like(from('b'), true, at: 3);
      final songs = await library.page(
        within: const Within(liked: true),
        order: SongOrder.mine,
      );
      expect([for (final s in songs) s.title], ['b', 'a']);
      expect(songs.every((s) => s.messageId < 0), isTrue);
    });

    test('from a profile never takes the place of another', () async {
      Song from(String file, [int message = 0]) =>
          song(message, chat: 5, unique: file, title: file, date: 1);
      await library.like(from('a'), true);
      await library.like(from('a'), false);
      await library.like(from('b'), true);
      await library.like(from('a', -1), true);
      expect(await liked(), unorderedEquals(['a', 'b']));
    });

    test('does not take the place of what its post has now', () async {
      await library.save([song(1, unique: 'new', title: 'New')]);
      await library.like(song(1, unique: 'old', title: 'Old'), true);
      expect(await liked(), ['Old']);
      expect([
        for (final s in await library.page()) s.title,
      ], unorderedEquals(['Old', 'New']));
    });

    test('does not show the numbers of another song', () async {
      const seen = (views: 7, reactions: 1, emoji: '');
      final other = song(-1, unique: 'a');
      await library.save([song(-1, unique: 'b', fame: seen)]);
      expect(await library.fame(other).first, noFame);
      expect(await library.fame(song(-1, unique: 'b')).first, seen);
    });

    test('has a key of its own on a profile', () {
      final a = song(-1, chat: 5, unique: 'a'),
          b = song(-1, chat: 5, unique: 'b');
      expect(a.key, isNot(b.key));
      expect(a.key, song(0, chat: 5, unique: 'a').key);
      expect(song(-1, unique: '').key, isNot(song(-2, unique: '').key));
    });

    test('keeps its own post, also when you have a copy', () async {
      final copy = song(1, chat: 1, unique: 'p', title: 'Copy', date: 1);
      final far = song(8, chat: 5, unique: 'p', title: 'Far', date: 9);
      await library.save([copy], chats: const [Chat(1, 'Mine')]);
      await library.like(far, true);
      expect(await liked(), ['Far']);
      await library.remove(1, [1]);
      expect(await liked(), ['Far']);
      await library.like(far, false);
      expect(await library.page(), isEmpty);
    });

    test('is not kept twice when only its file is known', () async {
      final far = song(8, chat: 5, unique: 'p', title: 'Far', date: 9);
      await library.like(far, true);
      await library.like(song(-1, chat: 5, unique: 'p', date: 9), true);
      await library.wantToSave([far]);
      expect(await library.db.select(library.db.songs).get(), hasLength(1));
    });

    test('stays liked when its download goes', () async {
      final tune = song(0, chat: 5, unique: 'p', title: 'Tune', date: 1);
      await library.like(tune, true);
      await library.wantSaved(['p']);
      await library.unsave(['p']);
      expect(await liked(), ['Tune']);
    });

    test('leaves your own copy in the lists when it goes', () async {
      final mine = song(1, chat: 1, unique: 'p', title: 'Pine', date: 2);
      await library.like(found, true);
      await library.save([mine], chats: const [Chat(1, 'Mine')]);
      await library.like(found, false);
      expect([for (final s in await library.page()) s.key], [mine.key]);
    });

    test('can be saved on the phone', () async {
      library.meet(far);
      await library.keep(found);
      await library.wantSaved(['p']);
      expect((await library.nextToSave({}))?.title, 'Pine');
      await library.unsave(['p']);
      expect(await keys(), isEmpty);
    });
  });

  test('any number of downloads can be removed at once', () async {
    final files = [for (var i = 0; i < 40000; i++) 'f$i'];
    await library.save([song(1, unique: 'f1')]);
    await library.wantSaved(['f1']);
    await library.unsave(files);
    expect(await library.saves().first, isEmpty);
    expect(await library.page(), hasLength(1));
  });

  test('the chats are only sent again when they look different', () async {
    await library.save(
      [song(1, date: 10), song(2, date: 20)],
      chats: const [Chat(1, 'Night Tapes')],
    );
    var sent = 0;
    final sub = library.chats().listen((_) => sent++);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(sent, 1);
    await library.setFame(1, 1, (views: 5, reactions: 0, emoji: ''));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(sent, 1);
    await library.setFame(1, 2, (views: 5, reactions: 0, emoji: ''));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(sent, 2);
    await sub.cancel();
  });

  test('many changes at once reach the screen together', () async {
    await library.save([song(1)], chats: const [Chat(1, 'Night Tapes')]);
    final counts = <int>[];
    final sub = library.chats().listen((c) => counts.add(c.single.songs));
    for (var i = 2; i <= 21; i++) {
      await library.save([song(i)]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(counts.last, 21);
    expect(counts.length, lessThan(5));
    await sub.cancel();
  });

  group('a chat with more songs than the phone keeps', () {
    late Library small;
    setUp(() async {
      small = Library(LibraryDb(NativeDatabase.memory()), perChat: 10);
      addTearDown(small.close);
      await small.save(
        [
          for (var i = 1; i <= 30; i++) song(i),
          song(31, unique: 'twice'),
          song(5, chat: 2, unique: 'u1-5', date: 1),
        ],
        chats: const [Chat(1, 'Big'), Chat(2, 'Small')],
        whole: true,
      );
    });
    Future<List<int>> left() async => [
      for (final s in await small.page(within: const Within(chat: 1)))
        s.messageId,
    ];

    test('loses the old ones, a few at a time', () async {
      await small.like(song(3), true);
      await small.played(song(4));
      await small.trim(step: 4);
      expect(await left(), [for (var i = 31; i > 21; i--) i, 4, 3]);
      expect(await small.depth(1).first, (
        from: 22,
        kept: 12,
        total: 31,
        keepAll: false,
      ));
      final all = await small.page();
      expect(all.where((s) => s.uniqueId == 'u1-5').single.chatId, 2);
      expect((await small.chats().first).first.songs, 31);
      expect((await small.depth(2).first)?.from, isNull);
    });

    test('is not cut for one new song', () async {
      await small.trim();
      await small.save([song(32)]);
      await small.trim();
      expect(await left(), hasLength(11));
      await small.save([song(33)]);
      await small.trim();
      expect(await left(), [for (var i = 33; i > 23; i--) i]);
    });

    test('takes no old song from an edit', () async {
      await small.like(song(3), true);
      await small.trim();
      await small.save([song(2), song(3, title: 'Edited')], back: true);
      expect((await left()).last, 3);
      expect(await small.page(query: 'edited'), hasLength(1));
    });

    test('a song you like while old ones go out stays', () async {
      for (var i = 1; i <= 8; i++) {
        final liking = small.like(song(i), true);
        final adding = i.isOdd ? small.addPlaylist('$i') : null;
        await small.trim(step: 3);
        await liking;
        await adding;
        final liked = await small.page(within: const Within(liked: true));
        expect(liked, hasLength(i));
        await small.save([song(100 + i)]);
      }
    });

    test('drops an answer that comes too late', () async {
      await small.trim();
      await small.save(
        [song(20)],
        history: (chat: 1, from: 25, older: 19, total: 31),
      );
      expect(await left(), hasLength(10));
      expect((await small.depth(1).first)?.from, 22);
    });

    test('keeps an old one that you play', () async {
      await small.trim();
      await small.played(song(7));
      expect((await small.recent(5).first).single.messageId, 7);
      await small.played(song(7, chat: 9, unique: 'far'));
      expect(await small.recent(5).first, hasLength(1));
      expect(
        await small.page(within: const Within(chat: 1), from: 22),
        hasLength(10),
      );
    });
  });
}
