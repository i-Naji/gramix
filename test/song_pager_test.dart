import 'dart:async';
import 'dart:math';

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/features/library/song_pager.dart';

import 'songs.dart';

void main() {
  late Library library;
  setUp(() {
    library = Library(LibraryDb(NativeDatabase.memory()));
    addTearDown(library.close);
  });

  Future<SongPager> pager({
    bool Function()? canMove,
    int? chat,
    bool liked = false,
    bool countChats = false,
  }) async {
    final it = SongPager(
      library,
      within: Within(chat: chat, liked: liked),
      canMove: canMove ?? () => true,
      calm: Duration.zero,
      countChats: countChats,
    );
    addTearDown(it.dispose);
    await pumpEventQueue();
    return it;
  }

  test('tells when the file is damaged', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-pager-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/library.sqlite')
      ..writeAsStringSync('not a library ' * 2000);
    library = Library(LibraryDb(NativeDatabase(file)));
    addTearDown(library.close);
    final it = await pager();
    expect(it.songs, isEmpty);
    expect(library.damaged.value, isTrue);
  });

  test('loads page after page, each once', () async {
    await library.save([for (var i = 0; i < 250; i++) song(i)]);
    final it = await pager();
    expect(it.songs, hasLength(100));
    await Future.wait([it.more(), it.more()]);
    expect(it.songs, hasLength(200));
    await it.more();
    await it.more();
    expect(it.songs, hasLength(250));
    expect(it.songs.map((s) => s.key).toSet(), hasLength(250));
    expect(it.count, 250);
  });

  test('knows in how many chats the songs of each page are', () async {
    await library.save(
      [
        for (var i = 0; i < 150; i++) song(i),
        song(1000, chat: 2, unique: 'u1-149'),
        song(1001, chat: 2, unique: 'u1-3', date: 0),
      ],
      chats: const [Chat(1, 'Tapes'), Chat(2, 'Friends')],
    );
    final it = await pager(countChats: true);
    Song find(String file) => it.songs.firstWhere((s) => s.uniqueId == file);
    expect(it.chatsWith(find('u1-149')), 2);
    expect(it.chatsWith(find('u1-140')), 1);
    await it.more();
    expect(it.chatsWith(find('u1-3')), 2);
  });

  test('a copy that is found later counts, and the songs stay', () async {
    await library.save(
      [song(1), song(2)],
      chats: const [Chat(1, 'Tapes'), Chat(2, 'Friends')],
    );
    final it = await pager(countChats: true, canMove: () => false);
    final file = it.songs.last;
    expect(it.chatsWith(file), 1);
    await library.save([song(1000, chat: 2, unique: file.uniqueId)]);
    await it.catchUp();
    expect(it.chatsWith(file), 2);
    expect(it.songs.map((s) => s.messageId), [2, 1]);
  });

  test('a list of your own is drawn again for a new count', () async {
    await library.save(
      [song(1)],
      chats: const [Chat(1, 'Tapes'), Chat(2, 'Friends')],
    );
    await library.like(song(1), true);
    final it = await pager(liked: true, countChats: true, canMove: () => false);
    await library.save([song(9, chat: 2, unique: it.songs.single.uniqueId)]);
    var drawn = 0;
    it.addListener(() => drawn = it.chatsWith(it.songs.single));
    await it.catchUp();
    expect(drawn, 2);
  });

  test('a slow answer to an old search is dropped', () async {
    await library.save([song(1, title: 'Sea'), song(2, title: 'Rain')]);
    final it = await pager();
    await Future.wait([it.search('sea'), it.search('rain')]);
    await pumpEventQueue();
    expect(it.songs.map((s) => s.title), ['Rain']);
    expect(it.count, 1);
  });

  test('a new search forgets how many the last one found', () async {
    await library.save([for (var i = 0; i < 4; i++) song(i)]);
    final it = await pager();
    await it.search('song 3');
    await pumpEventQueue();
    expect((it.counted, it.count), (true, 1));
    final search = it.search('');
    expect((it.counted, it.count), (false, 0));
    final next = it.search('song');
    await Future.wait([search, next]);
    await pumpEventQueue();
    expect((it.counted, it.count, it.songs.length), (true, 4, 4));
  });

  test('new songs wait while the list is scrolled', () async {
    await library.save([song(1)]);
    var top = false;
    final it = await pager(canMove: () => top);
    await library.save([song(2)]);
    await pumpEventQueue();
    expect(it.songs.map((s) => s.messageId), [1]);
    expect(it.count, 2);
    top = true;
    await it.catchUp();
    expect(it.songs.map((s) => s.messageId), [2, 1]);
  });

  test('a song that is no longer liked leaves a scrolled list', () async {
    await library.save([song(1), song(2), song(3)]);
    await library.like(song(1), true);
    await library.like(song(2), true);
    final it = await pager(canMove: () => false, liked: true);
    expect(it.songs, hasLength(2));
    await library.like(song(2), false);
    await library.like(song(3), true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(it.songs.map((s) => s.messageId), [1]);
  });

  test('a queue takes songs around the tapped one, at most 500', () async {
    await library.save([for (var i = 0; i < 900; i++) song(i)]);
    final it = await pager();
    await it.more();
    final (songs, start) = it.queueFrom(150);
    expect(songs, hasLength(it.songs.length - 50));
    expect(songs[start].key, it.songs[150].key);
    expect(start, 100);
  });

  test('new tags show up even if the count stays', () async {
    await library.save([song(1, title: 'Old')]);
    final it = await pager();
    await library.save([song(1, title: 'New')]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(it.songs.single.title, 'New');
  });

  test('a page asked for during a search does not mix in', () async {
    await library.save([
      for (var i = 0; i < 300; i++) song(i, title: i.isEven ? 'Sea' : 'Rain'),
    ]);
    final it = await pager();
    await Future.wait([it.search('sea'), it.more()]);
    await it.more();
    await it.more();
    expect(it.songs, hasLength(150));
    expect(it.songs.every((s) => s.title == 'Sea'), isTrue);
  });

  test('songs that lost views meanwhile are not shown twice', () async {
    Song seen(int i, int views) =>
        song(i, fame: (views: views, reactions: 0, emoji: ''));
    await library.save([for (var i = 0; i < 250; i++) seen(i, 1000 - i)]);
    final it = await pager(canMove: () => false);
    await it.sort(SongOrder.views);
    await library.save([for (var i = 0; i < 100; i++) seen(i, 899)]);
    await it.more();
    await it.more();
    await it.more();
    expect(it.songs, hasLength(250));
    expect({for (final song in it.songs) song.key}, hasLength(250));
  });

  test('a queue has no song twice after one lost views', () async {
    Song seen(int i, int views) =>
        song(i, fame: (views: views, reactions: 0, emoji: ''));
    await library.save([for (var i = 0; i < 150; i++) seen(i, 1000 - i)]);
    final it = await pager(canMove: () => false);
    await it.sort(SongOrder.views);
    await library.save([seen(3, 860)]);
    await it.more();
    final (queue, at) = it.queueFrom(0);
    expect(at, 0);
    expect(queue, hasLength(150));
    expect({for (final song in queue) song.key}, hasLength(150));
  });

  group('a chat with older songs on Telegram', () {
    final asked = <String>[];
    late Map<(String, int), Object> answers;
    late bool online;
    setUp(() async {
      asked.clear();
      online = true;
      answers = {};
      library = Library(library.db, perChat: 150);
      await library.save(
        [for (var i = 1; i <= 300; i++) song(i)],
        chats: const [Chat(1, 'Big')],
        whole: true,
      );
      await library.like(song(20), true);
      await library.trim();
    });
    ChatAudioPage page(int from, int to, {int next = 0}) => (
      songs: [for (var i = from; i >= to; i--) song(i)],
      next: next,
      total: 300,
    );
    Future<SongPager> chat({String query = '', SongOrder? order}) async {
      final it = SongPager(
        library,
        within: const Within(chat: 1),
        canMove: () => true,
        calm: Duration.zero,
        pause: Duration.zero,
        query: query,
        order: order,
        ask: () => !online
            ? null
            : (from, query) async {
                asked.add('$query$from');
                final answer = answers[(query, from)]!;
                return answer is ChatAudioPage ? answer : throw answer;
              },
      );
      addTearDown(it.dispose);
      await pumpEventQueue();
      return it;
    }

    List<int> ids(SongPager it) => [for (final s in it.songs) s.messageId];

    test('goes on with them after its own', () async {
      answers = {('', 151): page(151, 60, next: 60), ('', 60): page(59, 1)};
      final it = await chat();
      expect((it.isPart, it.depth?.total), (true, 300));
      await it.more();
      expect(ids(it), [for (var i = 300; i > 150; i--) i]);
      expect(asked, isEmpty);
      await Future.wait([it.more(), it.more()]);
      expect(ids(it).last, 60);
      expect(it.goesFar, isTrue);
      await it.more();
      await it.more();
      expect(ids(it), [for (var i = 300; i > 0; i--) i]);
      expect(it.goesFar, isFalse);
      expect(asked, ['151', '60']);
    });

    test('says when they can not be loaded, and asks again', () async {
      online = false;
      final it = await chat();
      await it.more();
      await it.more();
      expect(it.problem, isA<NoConnection>());
      await it.more();
      expect(it.songs, hasLength(150));
      online = true;
      answers = {('', 151): page(150, 1)};
      await it.retry();
      expect(it.problem, isNull);
      expect(it.songs, hasLength(300));
    });

    test('a search asks Telegram for what the phone does not have', () async {
      answers = {
        ('song 20', 0): page(209, 200, next: 200),
        ('song 20', 200): page(20, 20, next: 20),
        ('song 20', 20): page(2, 2),
      };
      final it = await chat(query: 'song 20');
      expect(ids(it), [220, for (var i = 209; i >= 200; i--) i, 20, 2]);
      expect(asked, ['song 200', 'song 20200', 'song 2020']);
    });

    test('a search in Telegram outlives changes of the library', () async {
      final answer = Completer<ChatAudioPage>();
      var questions = 0;
      final it = SongPager(
        library,
        within: const Within(chat: 1),
        canMove: () => true,
        calm: Duration.zero,
        pause: Duration.zero,
        query: 'far',
        ask: () => (from, query) {
          questions++;
          return answer.future;
        },
      );
      addTearDown(it.dispose);
      await pumpEventQueue();
      for (var i = 0; i < 3; i++) {
        await library.save([song(900 + i, chat: 2)], chats: [Chat(2, 'Other')]);
        await pumpEventQueue();
      }
      answer.complete(page(9, 7));
      await pumpEventQueue();
      expect(ids(it), [9, 8, 7]);
      await library.save([song(950, chat: 2)]);
      await pumpEventQueue();
      expect(ids(it), [9, 8, 7]);
      expect(questions, 1);
    });

    test('songs for other words do not mix in', () async {
      answers = {('one', 0): page(9, 7), ('two', 0): page(5, 4)};
      final it = await chat(query: 'one');
      expect(ids(it), [9, 8, 7]);
      final search = it.search('two');
      await library.save([song(960, chat: 2)], chats: const [Chat(2, 'B')]);
      await pumpEventQueue();
      await search;
      await pumpEventQueue();
      expect(ids(it), [5, 4]);
    });

    test('nothing is left out in one that nobody looked at yet', () async {
      await library.save([], chats: const [Chat(3, 'New')]);
      await library.save([
        song(500, chat: 3),
        song(20, chat: 3),
      ], chats: const []);
      final it = SongPager(
        library,
        within: const Within(chat: 3),
        canMove: () => true,
        calm: Duration.zero,
        pause: Duration.zero,
        ask: () => (from, query) async {
          final top = from == 0 ? 501 : from;
          final last = max(1, top - 100);
          return (
            songs: [for (var i = top - 1; i >= last; i--) song(i, chat: 3)],
            next: last == 1 ? 0 : last,
            total: 500,
          );
        },
      );
      addTearDown(it.dispose);
      await pumpEventQueue();
      while (it.goesFar) {
        await it.more();
      }
      expect(ids(it), [for (var i = 500; i > 0; i--) i]);
    });

    test('another order has only what is on the phone', () async {
      final it = await chat(order: SongOrder.title);
      await it.more();
      await it.more();
      expect(it.songs, hasLength(151));
      expect((it.isPart, it.goesFar), (true, false));
      expect(asked, isEmpty);
    });
  });
}
