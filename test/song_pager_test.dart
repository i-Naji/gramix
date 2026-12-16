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
}
