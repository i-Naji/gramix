import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/song.dart';

import 'songs.dart';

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

  test('a shuffled page has every song once', () async {
    await library.save([for (var i = 0; i < 50; i++) song(i)]);
    final mixed = await library.page(shuffled: true, limit: 50);
    expect(mixed.map((s) => s.messageId).toSet(), hasLength(50));
    expect(
      mixed.map((s) => s.messageId),
      isNot([for (var i = 49; i >= 0; i--) i]),
    );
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
    }) async {
      final all = <Song>[];
      while (true) {
        final page = await library.page(
          within: within,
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
  });

  Future<List<int>> all(
    SongOrder order, {
    Within within = const Within(),
  }) async {
    final seen = <int>[];
    Song? last;
    while (true) {
      final page = await library.page(within: within, after: last, limit: 7);
      if (page.isEmpty) return seen;
      seen.addAll([for (final song in page) song.messageId]);
      last = page.last;
    }
  }

  test('titles are sorted before artists', () async {
    await library.save([
      song(1, title: 'Blue Moon', artist: 'Kev'),
      song(2, title: 'Blue', artist: 'Zed'),
    ]);
    expect(await all(SongOrder.title), [2, 1]);
    expect(await library.page(query: 'moon kev'), hasLength(1));
  });

  group('a song from a chat that is not yours', () {
    test('has a key of its own on a profile', () {
      final a = song(-1, chat: 5, unique: 'a'),
          b = song(-1, chat: 5, unique: 'b');
      expect(a.key, isNot(b.key));
      expect(a.key, song(0, chat: 5, unique: 'a').key);
      expect(song(-1, unique: '').key, isNot(song(-2, unique: '').key));
    });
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
}
