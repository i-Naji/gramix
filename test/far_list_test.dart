import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/far_list.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

Json message(int id, {bool music = true}) => {
  'id': id,
  'chat_id': 1,
  'content': music
      ? {'@type': 'messageAudio', 'audio': audio(id)}
      : {'@type': 'messageText'},
};

Json audio(int id) => {
  'title': '$id',
  'audio': {
    'id': id,
    'size': 5,
    'remote': {'id': 'r$id', 'unique_id': 'u$id'},
  },
};

void main() {
  late FakeClient client;
  setUp(() => client = FakeClient());

  Future<List<String>> ask(
    SongList list,
    Song after, {
    bool shuffled = false,
    bool backwards = false,
  }) async => [
    for (final song in await farSongs(
      client,
      list,
      after,
      shuffled: shuffled,
      backwards: backwards,
    ))
      song.title,
  ];

  test('a shuffled channel goes on where its last page ended', () async {
    client.history[-7] = {
      90: (
        songs: [for (var i = 90; i > 50; i--) song(i)],
        next: 50,
        total: null,
      ),
    };
    for (var i = 0; i < 20; i++) {
      final songs = await ask(
        const SongList.channel(-7),
        song(90),
        shuffled: true,
      );
      expect(songs, hasLength(39));
      expect(songs.last, 'Song 51');
    }
  });

  group('a tag', () {
    const list = SongList.tag('🎧');

    test('goes on past messages without music', () async {
      client.answers['searchSavedMessages'] = (r) =>
          switch (r['from_message_id']) {
            9 => {
              'messages': [message(9), message(8, music: false)],
              'next_from_message_id': 8,
            },
            8 => {
              'messages': [message(8, music: false), message(7), message(6)],
              'next_from_message_id': 0,
            },
            _ => {'messages': <Json>[], 'next_from_message_id': 0},
          };
      expect(await ask(list, song(9)), ['7', '6']);
      expect(await ask(list, song(6)), isEmpty);
      expect(client.asked('searchSavedMessages').first['tag']['emoji'], '🎧');
    });

    test('goes back to newer ones, the nearest first', () async {
      client.answers['searchSavedMessages'] = (r) {
        expect(r['offset'], isNegative);
        return {
          'messages': r['from_message_id'] == 5
              ? [message(8), message(7), message(6, music: false), message(5)]
              : [message(8)],
          'next_from_message_id': 4,
        };
      };
      expect(await ask(list, song(5), backwards: true), ['7', '8']);
      expect(await ask(list, song(8), backwards: true), isEmpty);
    });
  });

  group('a profile', () {
    const list = SongList.profile(5);
    Song on(int id) => songOf(audio(id), chatId: 5)!;

    setUp(() {
      client.answers['getUserProfileAudios'] = (r) => {
        'total_count': 250,
        'audios': [
          for (var i = r['offset'] as int; i < 250; i++)
            if (i < (r['offset'] as int) + 100) audio(i + 1),
        ],
      };
    });

    test('goes on after a song, over its pages', () async {
      final songs = await ask(list, on(99));
      expect(songs.take(3), ['100', '101', '102']);
      expect(songs.last, '250');
      expect(await ask(list, on(250)), isEmpty);
    });

    test('goes back from a song', () async {
      expect((await ask(list, on(4), backwards: true)), ['3', '2', '1']);
    });

    test('mixes what is left', () async {
      final songs = await ask(list, on(200), shuffled: true);
      expect(songs.toSet(), {for (var i = 201; i <= 250; i++) '$i'});
      expect(songs.last, '250');
    });

    test('a song that was taken off it is no reason to stop', () async {
      expect((await ask(list, on(900))).first, '1');
      expect(await ask(list, on(900), backwards: true), isEmpty);
    });
  });

  group('a chat with only its newest songs on the phone', () {
    late Library library;
    setUp(() async {
      library = Library(LibraryDb(NativeDatabase.memory()), perChat: 3);
      addTearDown(library.close);
      await library.save(
        [for (var i = 1; i <= 9; i++) song(i, title: i.isOdd ? 'Sea' : 'Rain')],
        chats: const [Chat(1, 'Big')],
        whole: true,
      );
      await library.like(song(2), true);
      await library.trim();
    });
    ChatAudioPage page(List<int> songs, {int next = 0}) =>
        (songs: [for (final i in songs) song(i)], next: next, total: null);

    test('goes back over many matches on the phone', () async {
      final big = Library(library.db, perChat: 9000);
      await big.save(
        [for (var i = 1000; i < 7000; i++) song(i, chat: 2, title: 'Sea $i')],
        chats: const [Chat(2, 'Other')],
      );
      await big.save([], history: (chat: 2, from: 0, older: 1000, total: 9000));
      final back = await nextSongs(
        big,
        client,
        const SongList(Within(chat: 2), query: 'sea'),
        song(1200, chat: 2, title: 'Sea 1200'),
        shuffled: false,
        backwards: true,
      );
      expect(back.first.messageId, 1201);
      expect(client.log, isEmpty);
    });

    Future<List<int>> next(
      int after, {
      bool backwards = false,
      String query = '',
      TelegramClient? from,
    }) async => [
      for (final song in await nextSongs(
        library,
        from ?? client,
        SongList(const Within(chat: 1), query: query),
        song(after),
        shuffled: false,
        backwards: backwards,
      ))
        song.messageId,
    ];

    test('goes on with the ones on Telegram', () async {
      client.history[1] = {
        7: page([7, 6, 5], next: 5),
        5: page([5, 4, 3, 2, 1]),
      };
      expect(await next(9), [8, 7]);
      expect(await next(7), [6, 5]);
      expect(await next(5), [4, 3, 2, 1]);
      expect(await next(1), isEmpty);
    });

    test('comes back from them', () async {
      client.history[1] = {
        -4: page([5, 6, 7]),
      };
      expect(await next(4, backwards: true), [5, 6, 7]);
      expect(await next(7, backwards: true), [8, 9]);
      expect(await next(9, backwards: true), isEmpty);
    });

    test('a search ends, also with an old song you like', () async {
      await library.like(song(1, title: 'Sea'), true);
      client.matches[(1, 'sea', 0)] = page([9, 7], next: 7);
      client.matches[(1, 'sea', 7)] = page([5, 3, 1]);
      client.matches[(1, 'sea', 3)] = page([1]);
      final heard = [9];
      for (var i = 0; i < 9; i++) {
        final more = await next(heard.last, query: 'sea');
        if (more.isEmpty) break;
        heard.addAll(more);
      }
      expect(heard, [9, 7, 1, 5, 3]);
    });

    test('waits for a connection at the edge', () async {
      Future<List<Song>> ask(int after) => nextSongs(
        library,
        null,
        const SongList(Within(chat: 1)),
        song(after),
        shuffled: false,
        backwards: false,
      );
      expect(await ask(9), hasLength(2));
      await expectLater(ask(7), throwsA(isA<NoConnection>()));
    });

    test('a search has what the phone found first', () async {
      client.matches[(1, 'sea', 0)] = page([9, 7, 5], next: 5);
      client.matches[(1, 'sea', 5)] = page([5, 3, 1]);
      expect(await next(9, query: 'sea'), [7]);
      expect(await next(7, query: 'sea'), [5]);
      expect(await next(5, query: 'sea'), [3, 1]);
    });
  });
}
