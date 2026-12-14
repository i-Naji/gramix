import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/song.dart';

import 'songs.dart';

void main() {
  test('songs are still there after closing the file', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-library-');
    addTearDown(() => folder.delete(recursive: true));
    LibraryDb open() =>
        LibraryDb(NativeDatabase(File('${folder.path}/library.sqlite')));

    var db = open();
    await db
        .into(db.songs)
        .insert(
          SongsCompanion.insert(
            chat: -100,
            message: 7,
            uniqueId: 'u',
            remoteId: 'r',
            title: 'Surf',
            artist: 'Sea',
            mime: 'audio/mpeg',
            size: 10,
            duration: 3,
            date: 1700000000,
            words: 'surf sea',
            listed: true,
          ),
        );
    await db.close();
    db = open();
    expect((await db.select(db.songs).getSingle()).title, 'Surf');
    await db.close();
  });

  test('songs that are added show up right after', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-library-');
    addTearDown(() => folder.delete(recursive: true));
    final library = Library(LibraryDb.open(folder.path));
    final all = Completer<void>();
    final counting = library.count().listen((count) {
      if (count == 20) all.complete();
    });
    for (var i = 0; i < 20; i++) {
      await library.save([song(i)], chats: const [Chat(1, 'One')]);
      expect(await library.page(), hasLength(i + 1));
    }
    await all.future.timeout(const Duration(seconds: 15));
    await counting.cancel();
    await library.close();
  });

  test('a folder in order of date has each song once', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    await library.save(
      [
        for (var i = 0; i < 6; i++) song(i, chat: 1 + i % 2),
        song(6, chat: 1, unique: 'x', title: 'Old copy'),
        song(7, chat: 2, unique: 'x', title: 'Copy'),
        song(8, chat: 3, unique: 'x', title: 'Outside'),
      ],
      chats: const [Chat(1, 'One'), Chat(2, 'Two'), Chat(3, 'Three')],
    );
    await library.saveFolders([
      (id: 2, name: 'Both', chats: [1, 2]),
    ]);
    const within = Within(folder: 2);
    List<int> of(List<Song> songs) => [for (final s in songs) s.messageId];
    final first = await library.page(within: within, limit: 3);
    expect(of(first), [7, 5, 4]);
    final next = await library.page(
      within: within,
      limit: 9,
      after: first.last,
    );
    expect(of(next), [3, 2, 1, 0]);
    expect(
      of(
        await library.page(
          within: within,
          limit: 2,
          after: next.first,
          backwards: true,
        ),
      ),
      [4, 5],
    );
    expect(
      of(await library.page(within: within, order: SongOrder.oldest, limit: 3)),
      [0, 1, 2],
    );
    await library.close();
  });
}
