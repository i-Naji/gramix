import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

void main() {
  late Library library;
  setUp(() async {
    library = Library(LibraryDb(NativeDatabase.memory()));
    await library.save(
      [
        song(1, unique: 'a', artist: 'Sea', date: 1),
        song(2, chat: 2, unique: 'a', artist: 'Sea', date: 2),
        song(3, chat: 2, unique: 'b', artist: 'Rain', date: 3),
        song(4, chat: 2, unique: '', artist: 'Rain', date: 4),
      ],
      chats: const [Chat(1, 'Open'), Chat(2, 'Put away')],
      whole: true,
    );
  });

  Future<List<int>> found([Within within = const Within()]) async => [
    for (final song in await library.page(within: within)) song.messageId,
  ];

  test('archived chats stay out of the lists', () async {
    addTearDown(library.close);
    await library.saveArchive([2]);
    expect(await found(), [1]);
    expect(await library.count().first, 1);
    expect([for (final a in await library.artists().first) a.name], ['Sea']);
    expect(await library.page(query: 'rain'), isEmpty);
    expect(await found(const Within(chat: 2)), [4, 3, 2]);
    expect(await found(const Within(folder: archive)), [4, 3, 2]);
    expect((await library.folders().first).single.chats, {2});
  });

  test('a chat without songs is not counted', () async {
    addTearDown(library.close);
    await library.saveArchive([1, 2]);
    expect((await library.folders().first).single.chats, {1, 2});
    await library.remove(1, [1]);
    expect((await library.folders().first).single.chats, {2});
  });

  test('songs come back with their chat', () async {
    addTearDown(library.close);
    await library.saveArchive([2]);
    await library.saveArchive([]);
    expect(await found(), [4, 3, 2]);
    expect(await library.folders().first, isEmpty);
  });

  test('archived chats can be shown', () async {
    addTearDown(library.close);
    await library.saveArchive([2]);
    expect(await library.hidesArchive().first, isTrue);
    await library.hideArchive(false);
    expect(await library.hidesArchive().first, isFalse);
    expect(await found(), [4, 3, 2]);
    await library.save([song(5, chat: 2, unique: 'c')]);
    expect(await found(), [5, 4, 3, 2]);
    await library.hideArchive(true);
    expect(await found(), [1]);
  });

  test('new posts of an archived chat are hidden, too', () async {
    addTearDown(library.close);
    await library.saveArchive([2, 3]);
    await library.save(
      [
        song(9, chat: 3, unique: 'x'),
        song(10, chat: 3, unique: ''),
        song(11, chat: 3, unique: 'a'),
      ],
      chats: const [Chat(3, 'Late')],
    );
    expect(await found(), [1]);
    await library.save([song(6, unique: 'x', date: 0)]);
    expect(await found(), [1, 6]);
  });

  test('what is yours stays, wherever it was posted', () async {
    addTearDown(library.close);
    final b = song(3, chat: 2, unique: 'b');
    await library.like(b, true, at: 1);
    final list = await library.addPlaylist('Mine');
    await library.addTo(list, b);
    await library.played(b);
    await library.listened(b);
    await library.wantSaved(['b']);
    await library.saveArchive([2]);
    expect(await found(const Within(liked: true)), [3]);
    expect(await found(Within(playlist: list)), [3]);
    expect(await found(const Within(saved: true)), [3]);
    expect(await found(const Within(smart: Smart.mostPlayed)), [3]);
    expect((await library.playlists().first).single.songs, 1);
    expect(await library.recent(5).first, isEmpty);
    await library.hideArchive(false);
    expect((await library.recent(5).first).single.uniqueId, 'b');
    await library.hideArchive(true);
    expect((await library.nextToSave({}))?.uniqueId, 'b');
    expect((await library.songOf('b'))?.uniqueId, 'b');
    await library.saved('b', name: 'b.mp3');
    expect(await library.savedSize().first, 1);
  });

  test('your folders are left alone by the archive', () async {
    addTearDown(library.close);
    await library.saveArchive([2]);
    await library.saveFolders([
      (id: 5, name: 'Music', chats: [1, 2]),
    ]);
    expect(
      [for (final f in await library.folders().first) f.name],
      ['Music', 'Archived'],
    );
    expect(await found(const Within(folder: 5)), [4, 3, 2]);
    expect(await found(), [1]);
  });

  test('songs can be picked by length and age', () async {
    addTearDown(library.close);
    await library.save([
      song(20, duration: 100, date: 100),
      song(21, duration: 400, date: 200),
      song(22, duration: 4000, date: 300),
    ]);
    expect(await found(const Within(atLeast: 300)), [22, 21]);
    expect(await found(const Within(atLeast: 100, atMost: 400)), [21, 20]);
    expect(await found(const Within(since: 200)), [22, 21]);
  });

  group('Telegram', () {
    Json list(String type, int chat, {String of = 'chatListArchive'}) => {
      '@type': type,
      'chat_id': chat,
      'chat_list': {'@type': of},
    };

    test('says what is archived, and when that changes', () async {
      final client = FakeClient()..archived = [2];
      final sync = LibrarySync(library, busy: () => false)..start(client);
      addTearDown(sync.close);
      await pumpEventQueue();
      expect(await found(), [1]);

      client.archived = [];
      client.posts.add(
        list('updateChatRemovedFromList', 2, of: 'chatListMain'),
      );
      await pumpEventQueue();
      expect(await found(), [1]);
      client.posts.add(list('updateChatRemovedFromList', 2));
      await pumpEventQueue();
      expect(await found(), [4, 3, 2]);

      client.archived = null;
      client.posts.add(list('updateChatAddedToList', 1));
      await pumpEventQueue();
      expect(await found(), [4, 3, 2]);
      client.archived = [1];
      sync.online();
      await pumpEventQueue();
      expect((await library.folders().first).single.chats, {1});
    });

    test('is asked for the archive until it has no more', () async {
      addTearDown(library.close);
      var loads = 0;
      final chats = await chatsInArchive((request) async {
        expect(request['chat_list'], {'@type': 'chatListArchive'});
        if (request['@type'] == 'getChats') {
          return {
            'chat_ids': [1, 2],
          };
        }
        if (++loads == 2) throw const NotFound();
        return {'@type': 'ok'};
      });
      expect(chats, [1, 2]);
    });
  });
}
